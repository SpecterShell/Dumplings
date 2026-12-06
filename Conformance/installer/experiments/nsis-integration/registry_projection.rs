// SPDX-License-Identifier: GPL-3.0-or-later

// Only called with Pack's contiguous 3*i32 rows and room for count output indices.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn select_registry_writes(
    rows: *const i32,
    count: i32,
    output: *mut i32,
) -> i32 {
    if count <= 0 || rows.is_null() || output.is_null() {
        return if count == 0 { 0 } else { -1 };
    }
    let count = count as usize;
    let rows = unsafe { std::slice::from_raw_parts(rows, count * 3) };
    let output = unsafe { std::slice::from_raw_parts_mut(output, count) };
    let mut concrete = vec![false; count];
    let mut seen = vec![false; count];

    for row in rows.chunks_exact(3) {
        if row[2] == 0 {
            concrete[row[0] as usize] = true;
        }
    }
    let mut length = 0;
    for (index, row) in rows.chunks_exact(3).enumerate() {
        let id = row[1] as usize;
        if (row[2] != 0 && concrete[row[0] as usize]) || seen[id] {
            continue;
        }
        seen[id] = true;
        output[length] = index as i32;
        length += 1;
    }
    length as i32
}
