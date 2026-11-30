# OI-27 spike: supervision inside the Silica runtime embedded in a SwiftUI app

Question (requirements OI-27): with the Silica runtime running beside a SwiftUI host (the OI-13 layout), does a
supervisor restart actors that fail, including the FFI workers, while events and commands keep flowing? And what
happens to the app when the root supervisor gives up?

Answer: yes, restarts work, for plain actors and for FFI workers that fault inside C. But four findings change how the
viewer must be written (below). Run 2026-11-30 on macOS 26, Silica release compiler `silica-999897-macos-applesilicon`
(release "Compiler e53689e"), the Supervisor unit from the Silica repository at that release's commit.

## Layout

- `silica/dangerous_viewer_sup.silica`: the app's own root supervisor (one_for_one, at most 5 restarts in 60 s; no trial
  support units) over five children: `:dangerous_poster` and `:dangerous_poller` (FFI workers), `:window`,
  `:listener` and `:pump` (plain). Actors reach each other by registered name. The failure reporter is registered
  first (E2236) and has a report path of its own to the host.
- `host/viewer_host.c`: the C queue of OI-13; `viewer_next_event` now waits at most 250 ms; `viewer_fault` writes
  through a null pointer, to fault an FFI worker on purpose.
- `app/App.swift`: the SwiftUI host. Buttons send events and crash each actor.
- `./build.sh` (set `SILICA_COMPILER`; `SILICA_DIR` defaults to `~/silica`). Then:
  - `./spike --auto`: crash the listener, the window, the poller and the poster in turn, probe until events flow
    again, then send a burst of 5000 events. Exits 0 when every check passes.
  - `./spike --cap`: crash the listener 7 times, 300 ms apart, to go over the restart cap.
  - `./spike --cap --again`: the same, then start the Silica runtime a second time in the same process.
  - `./spike --cap --press restart` or `--press stop`: the same as `--cap`, then press a button of the stopped message
    (requirement 2.10). Restart starts the executable again with `--restarted-check`, which sends one event and exits.

## Results

`--auto`, 3 runs, all checks passed each time (numbers from run 2; the others were within a few ms):

| Crash | How | Failure report | Events flow again | Events lost |
| --- | --- | --- | --- | --- |
| listener | division by zero | `:language_error`, frame `listener` | yes, first probe answered 23 ms after the crash | 1 |
| window | division by zero | `:language_error`, frame `window` | yes, 28 ms; the replacement numbers events from 1 again | 1 |
| poller | null write in C (guarded) | `:foreign_fault`, frame `poller` | yes, 128 ms (the pump's kick, every 300 ms) | 0 |
| poster | null write in C (guarded) | `:foreign_fault`, frame `poster` | yes, 27 ms | 1 |

- The window kept its state across the listener's restart: one actor's failure does not touch its siblings
  (one_for_one), and exactly one report arrived for each crash, so no failure spread to another actor.
- The probes were 20 ms apart and the first one was always lost, so a restart takes less than about 25 ms; the spike did
  not measure it more finely.
- The lost event is the one already in the failed actor's mailbox behind the message that killed it: the mailbox ends
  with the actor. When the poller failed, nothing was lost, because events not yet taken stay in the C queue.
- After the four restarts, 5000 events were all answered, in order, in 54 ms.

`--cap`:

- Crashes 1 to 6 were reported. The 6th went over the cap: the supervisor stopped the other children (`:killed`), the
  poller failed with `actor_not_found` casting to `:listener` (its name was gone), and the root supervisor reported
  `:restart_intensity_breach`. The reporter called `cast_exit(70)`, and Silica's `main` returned 70 on its thread.
- **The process did not end.** The SwiftUI window stayed open with no Silica runtime behind it: events got no answer.

`--cap --again` (2 runs, the same each time):

- Starting `main` again in the same process worked: a new tree started and answered an event (`window 1 still-there`).
- But the process then could not exit: `exit()` aborted in the runtime's exit-time report drain
  (`silica_rt_report_drain_at_exit`, `_os_unfair_lock_recursive_abort`; macOS wrote a crash report). The runtime is not
  made to be started twice.

`--cap --press stop` and `--cap --press restart` (requirement 2.10, ruled after the runs above):

- When `main` returned, the host set its state and the window showed an alert, "The viewer has stopped", with Restart
  and Stop.
- Stop: the process exited with status 0; its exit handlers ran.
- Restart: the host started the executable again as a new process and exited with status 0; the new process started a
  fresh tree, answered an event (`window 1 after-restart`) and exited with status 0. No crash report was written for
  either process. A bundled app would ask NSWorkspace for a new instance instead of starting its executable; that was
  not tried.

## Findings that change the design

1. **A restarted actor gets no message.** Silica has no start hook, so an actor whose work is a loop of messages it sends
   itself (the poller) sits idle after a restart. The spike adds a pump: a timer actor that kicks the poller every 300 ms,
   and a poller that ignores kicks while it is looping. The poller in turn tells the pump it is alive, which restarts the
   pump's timer if the pump was the one replaced. A cost: up to 300 ms with no events after the poller restarts.
2. **Sending by name can kill the sender.** `cast_registered` and `cast_dangerous_registered` raise `actor_not_found`
   when no live actor holds the name (spec section 20.3.1), which is the case while the failed actor is being replaced
   and after the cap is reached. A plain `cast` to a reference never raises; it returns false if the actor has ended.
   In the first run the reporter sent its line through the poster that had just failed, raised, and, being
   unsupervised, was gone for good. The fix used here: the reporter has a relay and a poster of its own, looks the relay
   up in the registry (which answers `:not_found` instead of raising) and sends with plain `cast`. In the viewer, every
   send by name between supervised actors is a point where one failure can become two; the race is short (no second
   failure was seen in the `--auto` runs), but the reporter, and anything unsupervised, must not send by name.
3. **When the root supervisor gives up, the host must act.** Silica's `main` returns on its thread and the window stays
   open, dead. The host must watch for that return. Starting the runtime again in the same process is not an option
   (finding above). Ruled 2026-11-30 (requirement 2.10): the window shows a message with Restart (a new process) and
   Stop; both were shown to work.
4. **The runtime frees what the C wrapper returns.** A `struct` result's `text_ptr` is freed by the runtime
   (`silica_rt_ffi_string_out_and_free`), so the C host must return memory from `malloc`, or a null pointer for no text,
   never a constant: the first build returned `""` and aborted on the free. This corrects the OI-13 README, which said
   the returned buffers were leaked; they are not.

## Not shown

- A real mouse click (the buttons call the same push the script uses), and a failure on the Swift side.
- A fault in C on a thread that is not a guarded FFI worker (OI-13 showed Silica's handler takes every fatal signal).
- Nested supervisors, `one_for_all` or `rest_for_one`, and children with different message types (one supervisor's
  children here share one behaviour type: a string message and an int64 state).
- Orderly shutdown of the Silica threads when the app quits (still missing, as in OI-13).
- How long restarts take under load, and the cost of the pump's kicks over hours.
