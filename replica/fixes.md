# Fixes from real player feedback

Sample: **108 English Steam user reviews** of the reference game (88 "not recommended", 20 "recommended"
that carry a "but"), most recent first, read on the public Steam community review pages on 2026-12-17.
2 abusive reviews with no product feedback were left out. One source only: Reddit refused automated access
and Hacker News had no discussion of the game, so **every theme is thin (single source)**. Treat the ranking as
a strong hint from one community, not a measured trend. Steam has no stars, so `rating` is blank.
Quotes are verbatim excerpts ("…" marks a cut); full rows in `reviews.csv`, ranking in `feedback.md`.

## 1. What they hate (ranked)

1. **Too short, not enough content** — 31 reviews (29%), 1 source.
   "consider creating a game with more than 90 minutes of content..." https://steamcommunity.com/profiles/76561198995805770/recommended/3244220/
   "Why didn't the devs just allow you to keep digging down and exploring, if you want to? Add an infinite shop, keep upgrading, add more to discover..." https://steamcommunity.com/profiles/76561198030311754/recommended/3244220/
2. **The ending switches genre / is off-tone** — 26 reviews (24%), 1 source.
   "The ending becoming a different genre sucks. Would have preferred the hole just being deeper." https://steamcommunity.com/id/sethloaf/recommended/3244220/
   "it's poor design to take the player's tools away and force a stealth section." https://steamcommunity.com/profiles/76561198026019288/recommended/3244220/
3. **Upgrades are few and don't change how you play** — 23 reviews (21%), 1 source.
   "only 4 upgrades that go only like 5 levels deep each. This hurts when you realize buying upgrades is the main gameplay loop." https://steamcommunity.com/id/markpowpow/recommended/3244220/
   "They make no difference in gameplay, and are very basic." https://steamcommunity.com/id/FD12/recommended/3244220/
4. **The loop never evolves** — 15 reviews (14%), 1 source.
   "Good incremental games evolve as you play them. … this game does not really evolve beyond digging a hole faster" https://steamcommunity.com/id/CalculatedCalculatedCalculated/recommended/3244220/
5. **Clunky controls and unsatisfying feel** — 11 reviews (10%), 1 source.
   "there isn't an easy way to control where I'm going so I get caught on ledges" https://steamcommunity.com/id/Rain7Stormz/recommended/3244220/
   "It doesn't feel satisfying to dig, a lot of the sounds don't give any kind of satisfaction" https://steamcommunity.com/id/Rain7Stormz/recommended/3244220/
6. **Achievements locked until a second playthrough** — 9 reviews (8%), 1 source.
   "achievements don't unlock until the second playthrough. Literally no reason to do this except to unnecessarily inflate playtime." https://steamcommunity.com/id/moderatelyslowera/recommended/3244220/
7. **Click-per-scoop digging** — 8 reviews (7%), 1 source.
   "there are funnier ways to get tendinitis" https://steamcommunity.com/profiles/76561197975830740/recommended/3244220/
8. **Only one save slot / losing carried items** — 4 reviews (4%), thin.

## 2. What is missing (asked for by name)

- **Keep digging / more to dig, more ores and upgrades** — "if they added more to the game such as more ores and upgrades and you have to dig farther" https://steamcommunity.com/profiles/76561198755194124/recommended/3244220/
- **Things to discover underground** — "like finding interesting points underground - but there's none of that." https://steamcommunity.com/id/cool4345/recommended/3244220/
- **Variation in tools and challenges by depth** — "Would be nice if there was more variation in the tools/process/challenges as you go down" https://steamcommunity.com/profiles/76561198020005967/recommended/3244220/
- **Key rebinding, hold-to-dig** — "No setting to change keybindings." https://steamcommunity.com/id/Jinxer42/recommended/3244220/
- **A relaxing, digging-based ending** — "give a option for another ending that is about digging and relaxing" https://steamcommunity.com/profiles/76561198028253840/recommended/3244220/
- **A sense of accomplishment at the end** — "I never got that feeling of looking back at my handiwork" https://steamcommunity.com/id/CalculatedCalculatedCalculated/recommended/3244220/

## 3. What is unsolved (whole groups ignored)

- **Players who came for a cozy, relaxing game** and got a scare at the end ("If you don't like jumpscares or creepy things in your relaxing games, this one isn't for you." https://steamcommunity.com/profiles/76561198058072500/recommended/3244220/). → Positioning.
- **Players with hand strain / accessibility needs** (clicking, autoclicker for RSI). Thin (3 reviews).
- **Completionists** who want a reason to keep playing after the credits.

## Already solved in Kapibara Dig (no work needed)

Hold-to-dig from minute one · full key rebinding + gamepad · 3 save slots · finds are never lost ·
the ending is the cozy spa, no genre switch, no enemies · 60–90 min first run (balance sim).

## Fix plan (built in this pass)

| # | fix | size | evidence |
| --- | --- | --- | --- |
| F1 | **Upgrades that change play**: Wide Claws (dig 1 → plus → 3x3), Whisker Sense (finds glint through walls), Mud Slide (fast slide down + softer landings), Autumn Basket (auto-sell from the plot edge) | M | upgrades theme, 23 reviews |
| F2 | **Discoveries underground**: hidden burrow chambers in every layer, each with a chest of yuzu and a lore note in the journal | M | discovery 8 + content 31 |
| F3 | **Post-game that keeps going**: after the spring, keep digging; a spa decoration shop (lanterns, parasol, stepping stones, flower beds) as a yuzu sink and a "look at what I built" payoff | M | content 31, ending 26, accomplishment |
| F4 | **Feel**: acceleration, sprint, coyote time, jump buffer, auto step-up onto 1 m ledges, landing dip, hit-stop + shake on breaks, chunkier sounds, dust bursts | M | controls 11, ledges quote |
| F5 | **Achievements from the first run**, listed in the journal | S | achievements 9 |
| F6 | **Graphics**: per-vertex ambient occlusion, animated water shader, wind-swayed grass and trees, clouds, underground dust and fireflies, vignette | L | "graphics are fine" is the bar; user brief asks for professional look |

## Angle (positioning)

A. For cozy players who **hate a scary twist at the end of a relaxing game**, Kapibara Dig ends where it began:
   in warm water with your friends. Evidence: ending, 26 reviews, 1 source.
B. For incremental fans who found the genre **too short and too shallow**, Kapibara Dig's upgrades change *how* you dig
   and there is always another chamber to find. Evidence: short 31 + upgrades 23, 1 source.
C. For players whose **hands hurt from click-per-scoop digging**, hold to dig from minute one. Evidence: 8 reviews, thin.

**Recommended: A** (cozy, no twist), with B as the second line. It is the clearest gap and already true of the game.
Do not use the reference game's name in the app name, ads or store listing.
