# Glossary

Terms used in code, tests and docs. Thai UI words in brackets.

- **Landing page** [หน้าแรก] — `index.html`. Says what the game is, links to the solo game and the host, and takes a room code to join a show.
- **Solo game** [เล่นคนเดียว] — `solo.html`. One player answers multiple-choice questions alone, with lifelines (50:50, hint).
- **Show** [โหมดรายการ] — a live game for the program "genเบียว": one big screen, many contestants on phones, one host.
- **Big screen** [จอใหญ่] — `screen.html`, the display page shown to the audience. Display only: no controls, never sees which option is right before the reveal. Needs no login: the host opens it from a secret link (the room's screen key) that shows the question and its options. It plays the sounds after a tap.
- **Host** [พิธีกร] — the person running the show: reveal, mark right/wrong, next question. Plays the built-in deck without logging in; logs in with Google (allowlisted email) to play their own question sets. Controls the show from `host.html` on any device signed in to the account that opened the room (an anonymous room belongs to that one device). The controller shows the right answer to the host only.
- **Contestant** [ผู้เล่น] — a person playing on a phone. Signed in anonymously in the background; picks a display name and a team.
- **Buzz** [กดกระดิ่ง] — the only thing a contestant's phone does. The server orders buzzes by its own clock. The first contestant in the queue answers out loud and the host marks the answer right or wrong.
- **Steal** [แย่งตอบ] — what happens after a wrong answer. The host picks one in the settings, along with the points a wrong answer costs:
  - *open* [เปิดให้กดใหม่]: buzzing reopens;
  - *queue* [คนในคิวถัดไปตอบ]: phones can keep buzzing while someone answers, to line up (the phone shows its place in the queue), and the next eligible contestant in the queue answers. When the queue runs out, buzzing reopens.
  A contestant who answered wrong, and in a team show their whole team, cannot buzz again on the same question. When nobody is left, the question is revealed.
- **Team** [ทีม] — a show is solo, or has 2–4 teams with preset names and colours (red, blue, green, yellow) that the host can rename. Contestants pick a team when they join and can change it in the lobby; the host can move anyone at any time, and their points go with them. Team score is the sum of its members' points.
- **Room** [ห้อง] — one running show, joined with a room code or QR.
- **Built-in deck** [คำถามในตัว] — the questions that ship with the site, stored in the database and used by the solo game and the show. Only admins edit them, on `admin.html`; every edit is logged.
- **Question set** [ชุดคำถาม] — a host's own questions, private to the host, written on `sets.html`. A question is either multiple choice (the answer plus three distractors, read aloud by the host) or open (the host judges the spoken answer; the answer shows only at the reveal). A set plays in the order written, or shuffled.
- **Picture/music question** [ข้อภาพ/เพลง] — a question in a set that carries a picture link and/or a music link (YouTube, with a start time, or a direct audio file). Links only, no uploads; only https links are kept. The big screen shows the picture blurred, clearing over 20 seconds (or plain, per question), and plays the music from when the question opens; both hold while someone answers. A YouTube video stays covered until the reveal. The host can replay the music. Phones never get the links. A set of these is the picture/music round.
- **Allowlist** [บัญชีที่ใช้งานได้] — the Google emails that may write question sets. Admins manage it on `admin.html`.
- **Universe** [ทายอะไร] — what a game is about: anime [อนิเมะ] or Marvel films [หนัง Marvel / MCU], which covers the MCU and Marvel films outside it, not TV series. Every series (for Marvel, a film) belongs to one universe. Solo and the host pick one, and a game never mixes them, not even in the wrong choices. Best scores are kept per universe.
- **Difficulty** [ระดับ] — every built-in question has a level: easy [ง่าย], medium [กลาง] or hard [ยาก]. Solo and the host pick one level, or every level [ทุกระดับ], where each run of questions goes from easy to hard. An emoji question takes its series' emoji level. Question sets have no levels.
- **Snapshot** [สำเนา] — the last built-in deck the solo game loaded, cached in the browser and used when the database cannot be reached.
- **Admin** [ผู้ดูแล] — an allowlisted Google account that may manage the allowlist and edit the built-in deck. The first admin is added in the Supabase dashboard.

## Music queue

A separate party app on the same site: guests scan a QR code and add YouTube songs to play after the current one. Its words are kept apart from the show's (its queue is not the buzz queue).

- **Jukebox** [คิวเพลง] — one running music queue, with a 5-letter code (show rooms have 4). Anyone can open one, signed in anonymously. Deleted 2 days after its last song or setting change.
- **Owner** [เจ้าของคิว] — the person who opened the jukebox. Controls it from `queue-host.html` on their phone: play, pause, skip, remove, reorder (↑/↓, "play next", or drag), the approval switch and the song limit. Only the browser that opened it controls it. The owner adds songs like anyone else, by scanning the QR.
- **Player screen** [จอเล่นเพลง] — `queue-screen.html` on the TV or laptop that plays the sound, opened from the owner's secret link like the show's big screen. Shows the video full screen, the guests' QR bottom left, and every 2 minutes (and when a song starts) a circle bottom right with the song playing and the next one, for 8 seconds. Needs one tap before it can play sound. It tells the server when a song ends or cannot be played.
- **Guest** [แขก] — someone who scanned the QR (`queue.html`). Gives a name, sees the song playing and the whole queue with who asked, searches YouTube or pastes a link, and removes their own songs that have not played yet.
- **Request** [เพลงที่ขอ] — a song a guest added. Queued requests play in order of when they were asked, unless the owner moves them. Asking for a song that is already waiting or playing warns first ("มีคนเพิ่มแล้ว"); the guest can still add it.
- **Song limit** [โควตาเพลง] — how many requests one guest may have waiting (pending or queued, not playing). Default 2; the owner can change it.
- **Approval mode** [โหมดอนุมัติ] — off by default. When on, new requests wait as *pending* until the owner approves (they then take their place by request time) or rejects them.
- **Search** [ค้นเพลง] — YouTube search through our Edge Function: only people in a jukebox, 10 searches per person per hour, results kept 24 hours. Pasting a link costs no search.

## Werewolf notes

A separate helper on the same site for whoever runs a werewolf game played with real cards. One device, no room, no database. It records and prompts; it never works out who dies or who wins.

- **Moderator** [ผู้ดำเนินเกม] — the person running the werewolf game, on `werewolf.html`. Not the show's *host* [พิธีกร].
- **Player** [ผู้เล่น] — a name in the moderator's list. Alive or dead, which only the moderator changes. Not a *contestant*: a player uses no device.
- **Role** [บทบาท] — what a player's card says: werewolf, villager, seer, bodyguard, witch, hunter, cupid or jester. Unknown until the moderator notes who holds it, usually on the first night.
- **Wake order** [ลำดับปลุก] — the order the roles in play are called each night: cupid (first night only), bodyguard, werewolves, witch, seer. A role whose holders are all dead is still called, so the table learns nothing from the silence.
- **Script** [บทพูด] — the words the moderator reads aloud at each step.
- **Night note** [บันทึกกลางคืน] — whom a role picked on a given night. A record only: it changes nobody's alive/dead status.
