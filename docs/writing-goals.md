# Word counts and adaptive goals

A goal is a **total manuscript target**, not a number of new words to add. Existing chapter words
count. Titles never count.

Counting algorithm version 1 treats a word as a run of Unicode letters or numbers, including
combining marks, with internal straight/curly apostrophes and ASCII hyphens. `don't`, `can’t`, and
`mother-in-law` count as one each. `42` counts as one; `3.14` counts as two. Whitespace and other
punctuation separate words. Punctuation-only text and emoji count as zero. A continuous unspaced
Chinese or Japanese passage counts as one run. This is a documented counting convention, not
linguistic segmentation or a promise to match other word processors.

For target T, current manuscript words W, and calendar days D including today and the deadline:

```
remaining = max(0, T - W)
if remaining == 0: complete; required pace = 0
else if deadline < today: overdue; required pace unavailable
else: required pace = ceil(remaining / D)
```

D uses Gregorian calendar arithmetic in the novel's saved time zone, not elapsed seconds. DST and
leap days therefore behave as calendar dates. No missed-day penalty is added; fewer remaining days
automatically increase the pace.

| Example | Result |
| --- | --- |
| 80,000 target, 60,000 words, 10 days left | 20,000 remaining; 2,000/day |
| Miss a day; 9 days left | 20,000 remaining; 2,223/day |
| Then add 3,000 words | 17,000 remaining; 1,889/day |
| Deadline is today | All remaining words are today's required pace |
| Deadline passed, target unfinished | “Deadline passed”; edit the goal |
| Target reached, even after deadline | Complete; zero pace |
| Delete below the target after completion | Active or overdue again |
| No goal | Counts and Set a goal remain available |

Use **Set a goal** or **Edit goal** in the footer to change the target, deadline, or calendar time
zone. Changes recalculate the pace without rewriting past progress. Removing a goal preserves
writing and progress history.

**Today's committed words** is separate from **Required daily pace**. It tracks words committed
to the novel on the current calendar day, clamped at zero so deleting an older or imported chapter
never drives today's progress negative. Undo affects counts just like other edits. Unsaved
active-buffer changes appear in the live display; committed changes belong to the save's local date.
Typing across midnight can therefore attribute the pending change to the new day.

New novels use the system time zone at creation. Later time-zone changes affect future commits only;
historical progress keeps its original date and zone. The current-day figure sums records for
today's date in the novel's current zone. No-change days display zero without inserting a row. Goals
refresh at midnight, on wake, and after launch, including after long absences.
