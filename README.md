# Zartock Dispel Indicator

A thicker, brighter, animated dispel highlight for the default party and raid
frames.

The built-in highlight for a dispellable debuff is a thin border in dark
colours that is easy to miss, especially Disease (brown) and Poison (dark
green) on a green health bar. This addon adds its own highlight: a bold
coloured border, a soft glow and a tint over the frame, so you see at once
who needs a dispel and of what type.

## Features

- A thick border in the colour of the debuff type: Magic, Curse, Disease,
  Poison or Bleed.
- A soft glow around the frame and an optional tint over it.
- Animations: a pulse that fades the border and glow in and out, a ripple of
  dashes running around the frame, or no animation at all.
- Your own colour for each debuff type, with brighter defaults than the
  stock ones.
- Shows only the debuffs you can dispel yourself, or every dispellable
  debuff.
- An icon while Abolish Disease or Abolish Poison is on the unit, so you know
  a manual dispel may not be needed.
- A settings window with a live preview.

## Commands

| Command | What it does                                         |
| ------- | ---------------------------------------------------- |
| `/zdi`  | Opens or closes the settings window.                 |

## Good to know

The preview in the settings window updates straight away, but your party and
raid frames only pick up new settings after you press Reload UI (or type
`/reload`). The game locks the highlight frames once they are created, so
they cannot be restyled while you play.

Only the default Blizzard party and raid frames are supported, not frames
from other addons.

## Feedback

Found a bug or have a suggestion? Please open an issue on the project's
GitHub page.
