// What the "+" key explains on the rows of the Power & display category and on
// the joystick LEDs: what the setting does, what it costs, what to choose.
// Every text is an AppStrings key.

const batteryLifeHelp = [
  'Sets at once everything that decides how long the battery lasts: power, screen, sleep, eco mode and joystick LEDs.',
  'Longest battery life: 8 W and 60 Hz, then 6 W and 30 FPS once in eco mode. Made for 2D and older games; a heavy game will slow down.',
  'Balanced: 10 W and 60 Hz, then 8 W and 30 FPS. Performance: 20 W and 144 Hz, the battery empties much faster.',
  'On mains power nothing changes. Each value can still be changed below; the choice then reads Custom.',
];

const refreshRateHelp = [
  'How many times per second the screen draws itself. 60 Hz draws less power than 144 Hz.',
  '144 Hz only helps in games that go past 60 frames per second.',
];

const smartDockHelp = [
  'With a TV or a monitor plugged in, the built-in screen goes dark and the sound goes to HDMI. Both come back when it is unplugged.',
];

const screenOffHelp = [
  'The screen is one of the largest draws of the console. It goes dark after this long without a key, on the home screen or with a paused game behind the Guide menu.',
  'It never goes dark while you play. Any key lights it again.',
];

const autoSleepHelp = [
  'Once the screen is dark, the console goes to sleep after this long, on battery only. A sleeping console draws very little; an idle one empties its battery in a few hours.',
  'Your game stays where it was. The delay starts again if you unplug the console meanwhile.',
];

const panelSavingHelp = [
  'The screen lowers its backlight and brightens the picture to make up for it, on battery only.',
  'The stronger the level, the more it saves and the less faithful the colours are. Light is hard to notice; try Strong for text and 2D games.',
];

const chargeLimitHelp = [
  'A battery ages faster when it stays full. The limit suits a console that is mostly plugged in or docked.',
  'Turn it off before a day away: it gives back a fifth of the battery.',
];

const powerSourceHelp = [
  'Uses one power limit and screen rate when plugged in, another on battery, and switches as soon as you plug or unplug.',
  'On battery, the lower of this limit and the game’s own profile applies. A value you change while playing wins in that game, until you plug or unplug.',
];

const mainsTdpHelp = [
  'Plugged in, power costs no battery life: only heat and fan noise limit it.',
];

const batteryTdpHelp = [
  'The setting that matters most for battery life: it bounds what the processor and the graphics chip may draw.',
  '6 to 8 W: 2D and older games. 10 to 12 W: most games at 30 or 40 FPS. 15 W and more: heavy, recent games.',
  'The screen and the rest of the console add a few watts. The estimate comes from what was measured in your games.',
];

const batteryRefreshHelp = [
  '60 Hz draws less than 144 Hz and shows 30 and 60 FPS evenly.',
  'A 48 or 72 FPS limit needs 144 Hz, which costs battery life: prefer 30, 40 or 60 FPS on battery.',
];

const ecoModeHelp = [
  'Below the threshold, the console limits power and frame rate, lowers the screen and turns off the CPU boost, to keep what is left for your game.',
  'Everything goes back to its place once you plug in. A value you change while playing wins in that game.',
];

const ecoThresholdHelp = [
  'The battery level at which eco mode starts. The earlier it starts, the more you gain: at 30 %, almost a third of the battery is used sparingly.',
];

const ecoTdpHelp = [
  'The most the processor and the graphics chip may draw once in eco mode. A game already set lower keeps its own limit.',
];

const ecoFpsHelp = [
  '30 FPS asks for about half the work of 60 FPS. It is the limit that saves the most in a game that would otherwise run fast.',
];

const ecoBrightnessHelp = [
  'The screen comes down to this brightness when eco mode starts, never up. Your own level comes back when you plug in.',
  'Raise it by hand at any time: eco mode leaves it alone after that.',
];

const joystickLedsHelp = [
  'The rings around the joysticks draw power as long as they are lit, in games too. Turned off, they cost nothing.',
];
