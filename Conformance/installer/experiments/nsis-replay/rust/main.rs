// SPDX-License-Identifier: MIT
#![forbid(unsafe_code)]

use std::collections::{HashMap, HashSet};
use std::error::Error;
use std::ffi::OsStr;
use std::fs::{self, File};
use std::hint::black_box;
use std::io::{self, BufRead, BufWriter, Write};
use std::process::ExitCode;
use std::rc::Rc;
use std::time::{Duration, Instant};

type Id = u64;
type Key = u64;
type Value = u64;
type Flat = HashMap<Key, Value>;

enum Event {
    New(Id),
    Fork(Id, Id),
    Write(Id, Key, Value),
    Delete(Id, Key),
    Merge(Id, Vec<Id>),
}

fn decimal(field: &str) -> Result<u64, &'static str> {
    if field.is_empty() || !field.bytes().all(|byte| byte.is_ascii_digit()) {
        return Err("expected a nonnegative decimal integer");
    }
    field.parse().map_err(|_| "decimal integer exceeds UInt64")
}

fn parse_event(op: &str, fields: &mut dyn Iterator<Item = &str>) -> Result<Event, &'static str> {
    let mut number = || decimal(fields.next().ok_or("missing operand")?);
    let event = match op {
        "N" => Event::New(number()?),
        "F" => Event::Fork(number()?, number()?),
        "W" => Event::Write(number()?, number()?, number()?),
        "D" => Event::Delete(number()?, number()?),
        "M" => {
            let target = number()?;
            let mut sources = vec![number()?, number()?];
            for field in fields {
                sources.push(decimal(field)?);
            }
            return Ok(Event::Merge(target, sources));
        }
        _ => return Err("unknown operation"),
    };
    if fields.next().is_some() {
        return Err("extra operand");
    }
    Ok(event)
}

fn require_id(live: &HashSet<Id>, id: Id) -> Result<(), String> {
    if live.contains(&id) {
        Ok(())
    } else {
        Err(format!("unknown state {id}"))
    }
}

fn validate(live: &mut HashSet<Id>, event: &Event) -> Result<(), String> {
    match event {
        Event::New(id) | Event::Fork(id, _) => {
            if let Event::Fork(_, parent) = *event {
                require_id(live, parent)?;
            }
            if !live.insert(*id) {
                return Err(format!("state {id} already exists"));
            }
        }
        Event::Write(id, _, _) | Event::Delete(id, _) => require_id(live, *id)?,
        Event::Merge(target, sources) => {
            require_id(live, *target)?;
            for &id in sources {
                require_id(live, id)?;
            }
            for id in sources {
                if id != target {
                    live.remove(id);
                }
            }
        }
    }
    Ok(())
}

fn load(text: &str) -> Result<Vec<Event>, String> {
    let mut events = Vec::new();
    let mut live = HashSet::from([0]);
    let mut ended = false;
    for (index, line) in text.lines().enumerate() {
        let line_error = |message: &str| format!("line {}: {message}", index + 1);
        if ended {
            return Err(line_error("unexpected data after END"));
        }
        let mut fields = line.split('\t');
        let op = fields.next().unwrap_or_default();
        if op == "END" && fields.clone().next().is_none() {
            ended = true;
            continue;
        }
        let event = parse_event(op, &mut fields).map_err(line_error)?;
        validate(&mut live, &event).map_err(|err| line_error(&err))?;
        events.push(event);
    }
    Ok(events)
}

trait State: Default {
    fn fork(&mut self) -> Self;
    fn get(&self, key: Key) -> Option<Value>;
    fn write(&mut self, key: Key, value: Value);
    fn delete(&mut self, key: Key);
    fn entries(&self) -> impl Iterator<Item = (Key, Value)> + '_;
    fn from_flat(map: Flat) -> Self;
}

#[derive(Default)]
struct Eager(Flat);

impl State for Eager {
    fn fork(&mut self) -> Self {
        Self(self.0.clone())
    }

    fn get(&self, key: Key) -> Option<Value> {
        self.0.get(&key).copied()
    }

    fn write(&mut self, key: Key, value: Value) {
        self.0.insert(key, value);
    }

    fn delete(&mut self, key: Key) {
        self.0.remove(&key);
    }

    fn entries(&self) -> impl Iterator<Item = (Key, Value)> + '_ {
        self.0.iter().map(|(&key, &value)| (key, value))
    }

    fn from_flat(map: Flat) -> Self {
        Self(map)
    }
}

#[derive(Default)]
struct Shared {
    base: Rc<Flat>,
    overrides: HashMap<Key, Option<Value>>,
}

impl State for Shared {
    fn fork(&mut self) -> Self {
        if !self.overrides.is_empty() {
            let mut snapshot = (*self.base).clone();
            for (key, value) in std::mem::take(&mut self.overrides) {
                if let Some(value) = value {
                    snapshot.insert(key, value);
                } else {
                    snapshot.remove(&key);
                }
            }
            self.base = Rc::new(snapshot);
        }
        Self {
            base: Rc::clone(&self.base),
            overrides: HashMap::new(),
        }
    }

    fn get(&self, key: Key) -> Option<Value> {
        match self.overrides.get(&key) {
            Some(value) => *value,
            None => self.base.get(&key).copied(),
        }
    }

    fn write(&mut self, key: Key, value: Value) {
        self.overrides.insert(key, Some(value));
    }

    fn delete(&mut self, key: Key) {
        self.overrides.insert(key, None);
    }

    fn entries(&self) -> impl Iterator<Item = (Key, Value)> + '_ {
        self.base
            .iter()
            .filter(|(key, _)| !self.overrides.contains_key(*key))
            .map(|(&key, &value)| (key, value))
            .chain(
                self.overrides
                    .iter()
                    .filter_map(|(&key, &value)| value.map(|value| (key, value))),
            )
    }

    fn from_flat(map: Flat) -> Self {
        Self {
            base: Rc::new(map),
            overrides: HashMap::new(),
        }
    }
}

fn replay<S: State>(
    events: &[Event],
    mut on_merge: impl FnMut(Id, &S) -> io::Result<()>,
) -> io::Result<HashMap<Id, S>> {
    let mut states = HashMap::<Id, S>::from([(0, S::default())]);
    for event in events {
        // The load pass validates all state lifetimes before any replay runs.
        match *event {
            Event::New(id) => {
                states.insert(id, S::default());
            }
            Event::Fork(child, parent) => {
                let copy = states.get_mut(&parent).expect("validated parent").fork();
                states.insert(child, copy);
            }
            Event::Write(id, key, value) => states
                .get_mut(&id)
                .expect("validated state")
                .write(key, value),
            Event::Delete(id, key) => states.get_mut(&id).expect("validated state").delete(key),
            Event::Merge(target, ref sources) => {
                let mut merged = Flat::new();
                // Keep every input alive until the intersection has been computed.
                let inputs: Vec<&S> = sources.iter().map(|id| &states[id]).collect();
                let (first, others) = inputs.split_first().expect("validated sources");
                for (key, value) in first.entries() {
                    if others.iter().all(|source| source.get(key) == Some(value)) {
                        merged.insert(key, value);
                    }
                }
                for id in sources {
                    if *id != target {
                        states.remove(id);
                    }
                }
                let updated = states.entry(target).insert_entry(S::from_flat(merged));
                on_merge(target, updated.get())?;
            }
        }
    }
    Ok(states)
}

fn emit(
    output: &mut impl Write,
    prefix: char,
    id: Id,
    entries: impl Iterator<Item = (Key, Value)>,
) -> io::Result<()> {
    let mut pairs: Vec<_> = entries.collect();
    pairs.sort_unstable_by_key(|&(key, _)| key);
    write!(output, "{prefix}\t{id}")?;
    for (key, value) in pairs {
        write!(output, "\t{key}={value}")?;
    }
    writeln!(output)
}

fn emit_survivors<S: State>(output: &mut impl Write, states: &HashMap<Id, S>) -> io::Result<()> {
    let mut ids: Vec<_> = states.keys().copied().collect();
    ids.sort_unstable();
    for id in ids {
        emit(output, 'S', id, states[&id].entries())?;
    }
    Ok(())
}

fn run<S: State>(events: &[Event], runs: u64, output: &mut impl Write) -> io::Result<Duration> {
    let mut kernel = Duration::ZERO;
    for _ in 1..runs {
        let start = Instant::now();
        let states = black_box(replay::<S>(events, |_, _| Ok(()))?);
        kernel += start.elapsed();
        drop(states);
    }

    // Only the final repetition prints. Account for its streamed formatting
    // and writes separately, so the measured interval contains the simulation.
    let mut emission = Duration::ZERO;
    let start = Instant::now();
    let states = replay::<S>(events, |id, state| {
        let printing = Instant::now();
        let result = emit(output, 'M', id, state.entries());
        emission += printing.elapsed();
        result
    })?;
    kernel += start.elapsed().saturating_sub(emission);
    emit_survivors(output, &states)?;
    Ok(kernel)
}

fn cli() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    if args.len() == 1 && args[0] == "--self-test" {
        self_test()?;
        println!("NSIS replay self-test passed.");
        return Ok(());
    }
    let [trace, mode, repeats, output] = args.as_slice() else {
        return Err(
            "usage: nsis-replay <tracePath> <eager|shared> <repeatCount> <outputPath>".into(),
        );
    };
    let shared = match mode.to_str() {
        Some("eager") => false,
        Some("shared") => true,
        _ => return Err("mode must be eager or shared".into()),
    };
    let runs = decimal(repeats.to_str().ok_or("invalid repeatCount")?)?;
    if runs == 0 {
        return Err("repeatCount must be positive".into());
    }
    let trace = fs::canonicalize(trace)?;
    if fs::canonicalize(output).is_ok_and(|path| path == trace) {
        return Err("tracePath and outputPath must be distinct files".into());
    }
    let events = load(&fs::read_to_string(trace)?)?;
    let mut output = BufWriter::new(File::create(output)?);
    let kernel = if shared {
        run::<Shared>(&events, runs, &mut output)?
    } else {
        run::<Eager>(&events, runs, &mut output)?
    };
    output.flush()?;
    drop(output);

    let mut stdout = io::stdout().lock();
    writeln!(
        stdout,
        "{{\"Runs\":{runs},\"Events\":{},\"KernelMs\":{:.6}}}",
        events.len(),
        kernel.as_secs_f64() * 1_000.0
    )?;
    stdout.flush()?;
    drop(stdout);
    if std::env::var_os("DUMPLINGS_BENCH_WAIT").as_deref() == Some(OsStr::new("1")) {
        io::stdin().lock().skip_until(b'\n')?;
    }
    Ok(())
}

fn self_test() -> Result<(), Box<dyn Error>> {
    let trace = concat!(
        "W\t0\t11\t4\nW\t0\t2\t0\nF\t9\t0\nF\t7\t0\nD\t9\t11\nW\t7\t3\t9\nW\t0\t5\t9\n",
        "M\t7\t0\t7\t9\nN\t10\nM\t10\t7\t10\nN\t2\nW\t2\t0\t1\n",
        "W\t2\t18446744073709551615\t18446744073709551615\nF\t18446744073709551615\t2\n",
        "D\t2\t18446744073709551615\nEND\n",
    );
    let events = load(trace)?;
    let expected = b"M\t7\t2=0\nM\t10\nS\t2\t0=1\nS\t10\nS\t18446744073709551615\t0=1\t18446744073709551615=18446744073709551615\n";
    let mut eager = Vec::new();
    let mut shared = Vec::new();
    run::<Eager>(&events, 2, &mut eager)?;
    run::<Shared>(&events, 3, &mut shared)?;
    if eager != expected || shared != expected {
        return Err("self-test replay did not match canonical output".into());
    }
    Ok(())
}

fn main() -> ExitCode {
    match cli() {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("nsis-replay: {err}");
            ExitCode::from(2)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn replay_matches_canonical_output_with_overlapping_sources() {
        self_test().unwrap();
    }

    #[test]
    fn shared_forks_freeze_overrides_and_keep_parent_and_child_independent() {
        let mut parent = Shared::default();
        parent.write(2, 5);
        let mut child = parent.fork();
        assert!(parent.overrides.is_empty());
        assert!(Rc::ptr_eq(&parent.base, &child.base));
        let sibling = parent.fork();
        assert!(Rc::ptr_eq(&parent.base, &sibling.base));
        parent.delete(2);
        child.write(2, 0);
        let grandchild = child.fork();
        assert_eq!(grandchild.get(2), Some(0));
        assert_eq!(parent.get(2), None);
        assert!(!Rc::ptr_eq(&parent.base, &grandchild.base));
    }

    #[test]
    fn rejects_invalid_protocol_and_consumed_ids() {
        for trace in [
            "N\t0",
            "F\t1\t2",
            "W\t1\t0\t3",
            "D\t3\t0",
            "M\t1\t0\t0",
            "M\t0\t0\t2",
            "N\t1\nM\t0\t0\t1\nD\t1\t0",
            "N\t-1",
            "N\t+1",
            "N\t18446744073709551616",
            "N\t1\t2",
            "W\t0\t1\tNONE",
            "M\t0\t0",
            "END\t0",
            "END\nN\t1",
            "\u{feff}N\t1",
            "N\t1\r",
            "\n",
        ] {
            assert!(load(trace).is_err(), "accepted {trace:?}");
        }
        assert!(load("N\t1\r\nM\t0\t1\t1\r\n").is_ok());
    }
}
