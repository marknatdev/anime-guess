# 6. The big screen reads the room through a secret link

Date: 2026-12-07. Status: accepted.

## Context

From M5 the host controls the show from `host.html`, often on a phone, and the big screen only displays. The screen needs the question and its options, which phones never get (docs/adr/0004). The screen is usually a venue PC or TV browser that should not need anyone's login.

## Decision

Each room has a random `screen_key`. Only the host gets it from `room_state()`, and `host.html` shows the link and a QR code for it. `screen_state(code, key)` returns the room with the question and option texts but without which option is right or the host's note, and nothing of an open question's answer, until the reveal. Anyone may call it (role `anon` included); a wrong key returns null.

Control belongs to the account that opened the room: `my_room()` lets a second device on the same Google login find the room and control it. An anonymous room can only be controlled from the device that opened it.

## Consequences

- Whoever has the screen link sees the options early, never the right answer. Phones still get no options.
- A leaked link lasts for the room's life. Opening a new room (new code button) makes a new key.
- The screen needs no sign-in, so a venue PC needs nothing set up beyond opening the link.
