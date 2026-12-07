# Glossary

Terms used in code, tests and docs. Thai UI words in brackets.

- **Solo game** [เล่นคนเดียว] — `index.html`. One player answers multiple-choice questions alone, with lifelines (50:50, hint).
- **Show** [โหมดรายการ] — a live game for the program "genเบียว": one big screen, many contestants on phones, one host.
- **Big screen** [จอใหญ่] — the display page shown to the audience. Display only: no controls, never sees the answer before reveal. Needs no login.
- **Host** [พิธีกร] — the person running the show: reveal, mark right/wrong, next question. Plays the built-in deck without logging in; logs in with Google (allowlisted email) to play their own question sets. Controls from a phone from M5.
- **Contestant** [ผู้เล่น] — a person playing on a phone. Signed in anonymously in the background; picks a display name and a team.
- **Buzz** [กดกระดิ่ง] — the only thing a contestant's phone does. The server orders buzzes by its own clock. The first contestant in the queue answers out loud and the host marks the answer right or wrong.
- **Steal** [แย่งตอบ] — after a wrong answer, the turn passes to the next contestant in the buzz queue, or buzzing reopens. The host chooses which in the settings, and how many points a wrong answer costs. A contestant who answered wrong cannot buzz again on the same question.
- **Team** [ทีม] — contestants pick a team when they join; the host can move them before the game starts. Team score is the sum of its members' points.
- **Room** [ห้อง] — one running show, joined with a room code or QR.
- **Built-in deck** [คำถามในตัว] — the questions that ship with the site, stored in the database and used by the solo game and the show. Only admins edit them, on `admin.html`; every edit is logged.
- **Question set** [ชุดคำถาม] — a host's own questions, private to the host, written on `sets.html`. A question is either multiple choice (the answer plus three distractors, read aloud by the host) or open (the host judges the spoken answer; the answer shows only at the reveal). A set plays in the order written, or shuffled.
- **Allowlist** [บัญชีที่ใช้งานได้] — the Google emails that may write question sets. Admins manage it on `admin.html`.
- **Snapshot** [สำเนา] — the last built-in deck the solo game loaded, cached in the browser and used when the database cannot be reached.
- **Admin** [ผู้ดูแล] — an allowlisted Google account that may manage the allowlist and edit the built-in deck. The first admin is added in the Supabase dashboard.
