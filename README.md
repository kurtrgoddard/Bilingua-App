# Switche pas

Saturday groceries in French at the Boyce Market, Fredericton. Groups of three:
one person who speaks French, two who are learning, one errand card. Nobody
switches to English. Free.

Live at https://bilingua.app

## Running a Saturday

1. Open https://bilingua.app/equipe.html with the operator key.
2. Propose a Saturday at least two days ahead, then use the email button to ask
   who can come. It opens your own mail app with everyone in BCC and the message
   written in both languages. The site never sends email by itself.
3. By Thursday night, with 2 people who speak French and 4 who are learning,
   fill in the meeting spot, confirm it, and email everyone. Otherwise call it off.
4. Bring blue painter's tape, a marker, and the cards (print them at /cartes.html).
   "How to run the hour" on the same page walks through the morning.
5. Afterwards, enter how many came. That is the only number that matters.
   Then "Invite people back".

A date that isn't confirmed by midnight Thursday comes off the site by itself.
Everyone stays on the list, but they still need an email from you.

## How it is built

| Where | What |
|---|---|
| `site/` | The website. Plain files, no build step to deploy. |
| `design/switche-pas/` | The drawn switch and the source of the main page. Edit `index.src.html`, then run `python3 design/switche-pas/build.py` (needs `shapely`). |
| `site/missions.js` | The errand cards. |
| `supabase/migrations/0004` to `0007` | Tables, rules, permissions, the Thursday deadline, a daily note of the counts, and the daily deletion of old signups. |
| `supabase/functions/switche-pas/` | The only endpoint the site calls. |
| `legal/`, `LEGAL-ANALYSIS.md` | Research notes from July 2026. Not legal advice, and written for the earlier version. |
| `archive/2026-07-la-table/` | The earlier versions: the game, the reserved tables, and their planning docs. |

Pushing `site/` to `main` publishes to bilingua.app (GitHub Pages) and to Netlify.

The operator key is in `bilingua.config`. To change it, in the Supabase SQL editor:

    update bilingua.config set value = 'a-long-random-string', updated_at = now()
    where key = 'operator_key';

## Rules worth keeping

- Threes, never pairs. Always at the market, always with someone in charge at the meeting spot.
- The site shows how many are coming, never who. It does not say when an email
  is already on the list, because that would let someone check on a person.
- No date goes up until someone has agreed to run it.
- Calling a Saturday off never empties the list.
- The phone number for the morning goes in the confirmation email, never on the site.
- When someone is removed for how they behaved, only a keyed fingerprint of their
  address is kept, for a year. It flags them to the operator. It never blocks them
  on the page, and never tells them.
