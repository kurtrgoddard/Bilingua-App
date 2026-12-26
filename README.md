# Switche pas

Saturday groceries in French at the Boyce Market, Fredericton. Groups of three:
one person who speaks French, two who are learning, one errand card. Nobody
switches to English. Free.

Live at https://bilingua.app

## Running a Saturday

1. Open https://bilingua.app/equipe.html with the operator key.
2. When there are 2 people who speak French and 4 who are learning, pick the
   date and the meeting spot, and confirm it. The site updates itself.
3. "Email people" opens your own mail app with everyone in BCC and the message
   written in both languages. The site never sends email by itself.
4. Bring blue painter's tape, a marker, and the cards (print them at /cartes.html).
5. Afterwards, enter how many came. That is the only number that matters.

Fewer than six people? Call it off from the same page and email them.

## How it is built

| Where | What |
|---|---|
| `site/` | The website. Plain files, no build step to deploy. |
| `design/switche-pas/` | The drawn switch and the source of the main page. Edit `index.src.html`, then run `python3 design/switche-pas/build.py` (needs `shapely`). |
| `site/missions.js` | The errand cards. |
| `supabase/migrations/0004_switche_pas.sql` | Tables, rules, permissions, and the daily deletion of old signups. |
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
