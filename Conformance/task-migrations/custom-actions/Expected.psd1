@{
  # Columns: New, Changed, Updated (including overlap and force), Rollbacked.
  # An empty string means no effects. Unchanged always has no effects.
  'New|Changed|Updated:Print,Write;Changed|Updated:Message,Submit'                                          = @('PW', 'PWMS', 'PWMS', '')
  'New|Changed|Updated:Print,Write;Updated:Message,Submit'                                                  = @('PW', 'PW', 'PWMS', '')
  'New|Updated:Print,Write;Updated:Message,Submit'                                                          = @('PW', '', 'PWMS', '')
  'New|Changed|Updated:Print,Write,Message;New|Updated:Submit'                                              = @('PWMS', 'PWM', 'PWMS', '')
  'New|Changed|Updated|Rollbacked:Print,Write;Changed|Updated:Message;Updated:Submit'                       = @('PW', 'PWM', 'PWMS', 'PW')
  'New|Changed|Updated|Rollbacked:Print,Write;Changed|Updated|Rollbacked:Message;Updated:Submit'            = @('PW', 'PWM', 'PWMS', 'PWM')
  'New|Changed|Updated|Rollbacked:Print,Write;Changed|Updated|Rollbacked:Message;Updated|Rollbacked:Submit' = @('PW', 'PWM', 'PWMS', 'PWMS')
}
