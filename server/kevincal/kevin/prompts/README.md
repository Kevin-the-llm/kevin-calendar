# Kevin's prompts

One file per feature. `kevin/prompts.py` fills the `$names`. Words of events and of
the person only go in through it: each on one line, cut short, and with `<` and `>`
turned into `‹` and `›`. So they can't close a block or look like one of our lines.

| File | For | Kevin answers with |
| --- | --- | --- |
| `fence.txt` | Goes before each block of events | |
| `quick-add.txt` | An event from a sentence | `TITLE:`, `DATE:` and so on, one line each |
| `ask.txt` | A question about the calendar | A few plain lines, then `USED:` with event numbers |
| `crash.txt` | A log that the app sent | A few plain lines |
| `calendar-helper-system.txt` | The `calendar-helper` entry's own prompt in LibreChat. The kevin-deploy chart puts it in `librechat.yaml` | |

After a change, run `python -m kevincal.kevin.evaluate` against the real model. A
prompt that misses the pass mark doesn't ship.
