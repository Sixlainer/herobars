import manifest from "./appmeta/manifest.json";

const APP = manifest.id;
const API = `http://${__BUSY_ADDR__}/api`;

const WIDTH = 72;

const WHITE = "#FFFFFFFF";
const DIM = "#FFFFFF90";
const TRACK = "#FFFFFF20";
const XP = "#9A30E8FF";
const XP_RESTED = "#3A7DFFFF";
const GHOST_TEXT = "#9CCBFFFF";
const GAIN = "#E9B8FFFF";
const GOLD = "#FFC400FF";

const GAIN_GROW = 12;
const GAIN_HOLD = 10;
const LEVEL_UP_FRAMES = 24;
const COIN_FRAMES = 14;
const SPENT = "#FF7060FF";
const FRAME_MS = 50;

const CLASSES: Record<string, [string, string]> = {
  WARRIOR: ["Warrior", "#C69B6DFF"],
  PALADIN: ["Paladin", "#F48CBAFF"],
  HUNTER: ["Hunter", "#AAD372FF"],
  ROGUE: ["Rogue", "#FFF468FF"],
  PRIEST: ["Priest", "#FFFFFFFF"],
  DEATHKNIGHT: ["DK", "#C41E3AFF"],
  SHAMAN: ["Shaman", "#0070DDFF"],
  MAGE: ["Mage", "#3FC7EBFF"],
  WARLOCK: ["Warlock", "#8788EEFF"],
  MONK: ["Monk", "#00FF98FF"],
  DRUID: ["Druid", "#FF7C0AFF"],
  DEMONHUNTER: ["DH", "#A330C9FF"],
  EVOKER: ["Evoker", "#33937FFF"],
};

function xpm(rows: string[], colors: Record<string, string>): string {
  const keys = Object.keys(colors);
  const lines = ["! XPM2", `${rows[0].length} ${rows.length} ${keys.length + 1} 1`, ". c none"];
  for (const key of keys) lines.push(`${key} c ${colors[key]}`);
  return lines.concat(rows).join("\n");
}

const ALLIANCE_ICON = xpm(
  ["YYYYYYYY", "YBBBBBBY", "YBBYYBBY", "YBYYYYBY", "YBBYYBBY", ".YBBBBY.", "..YBBY..", "...YY..."],
  { Y: "#FFC400", B: "#1C4FD8" },
);
const HORDE_ICON = xpm(
  ["R......R", "RR.RR.RR", ".RRRRRR.", ".RRDDRR.", "RRRDDRRR", ".RRRRRR.", "..RRRR..", "...RR..."],
  { R: "#E01818", D: "#600808" },
);
const NEUTRAL_ICON = xpm(
  ["..GGGG..", ".GGGGGG.", "GGGGGGGG", "GGGGGGGG", "GGGGGGGG", "GGGGGGGG", ".GGGGGG.", "..GGGG.."],
  { G: "#808890" },
);

const TOMBSTONE = xpm(
  [
    "...SSSSSSS...",
    "..SSSSSSSSS..",
    ".SSSSSSSSSSS.",
    ".SSSSSDSSSSS.",
    ".SSSSSDSSSSS.",
    ".SSSDDDDDSSS.",
    ".SSSSSDSSSSS.",
    ".SSSSSDSSSSS.",
    ".SSSSSDSSSSS.",
    ".SSSSSSSSSSS.",
    ".SSSSSSSSSSS.",
    ".SSSSSSSSSSS.",
    "GGGGGGGGGGGGG",
    "GGGGGGGGGGGGG",
  ],
  { S: "#9098A0", D: "#30343A", G: "#1E7A1E" },
);

const GHOST = xpm(
  [
    "...WWWWW...",
    "..WWWWWWW..",
    ".WWWWWWWWW.",
    ".WWKWWWKWW.",
    ".WWKWWWKWW.",
    ".WWWWWWWWW.",
    ".WWWWWWWWW.",
    ".WWWWKWWWW.",
    ".WWWWWWWWW.",
    ".WWWWWWWWW.",
    ".WWWWWWWWW.",
    ".WW.WWW.WW.",
    ".W...W...W.",
  ],
  { W: "#CFE6FF", K: "#000000" },
);

function coin(color: string): string {
  return xpm([".CC.", "CCCC", "CCCC", ".CC."], { C: color });
}

const COINS = {
  gold: coin("#FFC400"),
  silver: coin("#C8C8D0"),
  copper: coin("#C8662A"),
};
type CoinKind = keyof typeof COINS;

interface CharacterState {
  level: number;
  xp: number;
  xpMax: number;
  rested: boolean;
  money: number;
  dead: boolean;
  ghost: boolean;
  classId: string;
  faction: string;
}

type Element = Record<string, unknown>;

function textWidth(value: string): number {
  let width = 0;
  for (const ch of value.split("")) {
    if (ch === "1" || ch === "/" || ch === " ") width += 3;
    else if (ch === "l" || ch === "." || ch === "i") width += 2;
    else if (ch >= "A" && ch <= "Z") width += 5;
    else width += 4;
  }
  return Math.max(0, width - 1);
}

function compact(value: number): string {
  if (value < 10000) return String(value);
  if (value < 1000000) return `${Math.floor(value / 100) / 10}k`;
  return `${Math.floor(value / 100000) / 10}m`;
}

function text(id: string, value: string, x: number, top: number, color: string): Element {
  return { id, type: "text", text: value, font: "small", color, x, y: top - 2, align: "top_left", z_index: 2 };
}

function bitmap(id: string, data: string, x: number, y: number): Element {
  return { id, type: "xpmbitmap", data, x, y, z_index: 2 };
}

function rect(id: string, x: number, y: number, width: number, height: number, color: string): Element {
  return {
    id,
    type: "rectangle",
    x,
    y,
    width,
    height,
    fill: "solid",
    fill_colors: [color],
    border_width: 0,
    z_index: 1,
  };
}

function moneyParts(money: number): [number, CoinKind][] {
  const total = Math.max(0, Math.floor(money));
  const gold = Math.floor(total / 10000);
  const silver = Math.floor(total / 100) % 100;
  const copper = total % 100;
  if (total < 100) return [[copper, "copper"]];
  if (total < 10000) {
    return [
      [silver, "silver"],
      [copper, "copper"],
    ];
  }
  return [
    [gold, "gold"],
    [silver, "silver"],
    [copper, "copper"],
  ];
}

function moneyRow(money: number, color: string): { elements: Element[]; left: number } {
  const parts = moneyParts(money);
  let total = (parts.length - 1) * 2;
  for (const part of parts) total += textWidth(String(part[0])) + 1 + 4;

  const elements: Element[] = [];
  let x = WIDTH - total;
  const left = x;
  for (const part of parts) {
    const label = String(part[0]);
    const kind = part[1];
    elements.push(text(`m_${kind}`, label, x, 8, color));
    x += textWidth(label) + 1;
    elements.push(bitmap(`c_${kind}`, COINS[kind], x, 9));
    x += 4 + 2;
  }
  return { elements, left };
}

function xpCaption(state: CharacterState, room: number): string {
  const options = [
    `${state.xp}/${state.xpMax}`,
    `${compact(state.xp)}/${compact(state.xpMax)}`,
    `${Math.floor((state.xp * 100) / state.xpMax)}%`,
  ];
  for (const option of options) {
    if (textWidth(option) <= room) return option;
  }
  return "";
}

interface GainAnimation {
  amount: number;
  from: number;
  step: number;
}

function xpPixels(state: CharacterState): number {
  if (state.xpMax <= 0) return 0;
  return Math.max(0, Math.min(WIDTH, Math.round((state.xp / state.xpMax) * WIDTH)));
}

interface CoinAnimation {
  from: number;
  step: number;
}

function card(state: CharacterState, gain: GainAnimation | null, coins: CoinAnimation | null): Element[] {
  const known = CLASSES[state.classId];
  const className = known ? known[0] : "Hero";
  const classColor = known ? known[1] : WHITE;
  const icon =
    state.faction === "Alliance" ? ALLIANCE_ICON : state.faction === "Horde" ? HORDE_ICON : NEUTRAL_ICON;

  const rolled = coins
    ? Math.round(coins.from + ((state.money - coins.from) * (coins.step + 1)) / COIN_FRAMES)
    : state.money;
  const money = coins
    ? moneyRow(rolled, state.money >= coins.from ? GOLD : SPENT)
    : moneyRow(state.money, WHITE);
  const elements: Element[] = [
    bitmap("faction", icon, 0, 0),
    text("name", `${className} ${state.level} lvl`, 10, 1, classColor),
  ].concat(money.elements);

  if (state.xpMax > 0) {
    const target = xpPixels(state);
    const growing = gain !== null && gain.step < GAIN_GROW;
    const progress = gain ? Math.min(1, gain.step / GAIN_GROW) : 1;
    const eased = 1 - (1 - progress) * (1 - progress);
    const filled = gain ? Math.round(gain.from + (target - gain.from) * eased) : target;

    const caption = gain ? `+${compact(gain.amount)} xp` : xpCaption(state, money.left - 3);
    elements.push(text("xp_text", caption || " ", 0, 8, gain ? GAIN : DIM));
    elements.push(rect("xp_track", 0, 14, WIDTH, 2, TRACK));
    const barColor = state.rested ? XP_RESTED : XP;
    elements.push(rect("xp_fill", 0, 14, Math.max(1, filled), 2, filled > 0 ? barColor : "#00000000"));
    elements.push(rect("xp_spark", growing ? Math.max(0, filled - 1) : -4, 13, 2, 3, WHITE));
  }
  return elements;
}

function deathScreen(state: CharacterState, tick: number): Element[] {
  if (state.ghost) {
    return [
      bitmap("ghost", GHOST, 6, tick % 4 < 2 ? 1 : 2),
      { id: "death_text", type: "text", text: "Ghost", font: "normal", color: GHOST_TEXT, x: 26, y: 2, align: "top_left" },
    ];
  }
  return [
    bitmap("tomb", TOMBSTONE, 5, 2),
    { id: "death_text", type: "text", text: "You died", font: "condensed", color: WHITE, x: 24, y: 2, align: "top_left" },
  ];
}

function levelUpScreen(state: CharacterState, step: number): Element[] {
  const bright = step % 4 < 2;
  return [
    { id: "lvl_up", type: "text", text: `LEVEL ${state.level}`, font: "normal", color: bright ? GOLD : WHITE, x: 36, y: 6, align: "center", z_index: 2 },
    rect("lvl_bar", 0, 14, Math.min(WIDTH, Math.round(((step + 1) / LEVEL_UP_FRAMES) * WIDTH * 2)), 2, bright ? WHITE : GOLD),
  ];
}

const STONE_ROWS = [
  "..SSSSS..",
  ".SSBBBSS.",
  "SSBSSSBSS",
  "SBSSBBSBS",
  "SBSBSBSBS",
  "SBSBBSSBS",
  "SSBSSSBSS",
  ".SSBBBSS.",
  "..SSSSS..",
];
const STONES = ["#1C5AA8", "#2F8CE8", "#7FD0FF", "#2F8CE8"].map((glow) =>
  xpm(STONE_ROWS, { S: "#5A6068", B: glow }),
);

const FRAME_GOLD = "#C8A040FF";
const PARCHMENT = "#3A2408FF";
const PARCHMENT_DARK = "#140C02FF";
const QUEST_YELLOW = "#FFD100FF";

function waitingScreen(step: number, title: string, hint: string): Element[] {
  return [
    {
      id: "wait_box",
      type: "rectangle",
      x: 0,
      y: 0,
      width: WIDTH,
      height: 16,
      radius: 2,
      fill: "gradient_v",
      fill_colors: [PARCHMENT, PARCHMENT_DARK],
      border_width: 1,
      border_color: FRAME_GOLD,
      z_index: 1,
    },
    bitmap("wait_stone", STONES[step % STONES.length], 3, 3),
    text("wait_title", title, 15, 2, QUEST_YELLOW),
    text("wait_hint", hint, 15, 9, DIM),
  ];
}

function num(value: unknown): number | undefined {
  return typeof value === "number" && value === value ? value : undefined;
}

function parse(body: string): CharacterState | null {
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(body) as Record<string, unknown>;
  } catch {
    return null;
  }
  const level = num(data.level);
  if (data.ok === false || level === undefined) return null;
  return {
    level,
    xp: num(data.xp) ?? 0,
    xpMax: num(data.xpMax) ?? 0,
    rested: data.resting === true || (num(data.xpRested) ?? 0) > 0,
    money: num(data.money) ?? 0,
    dead: data.dead === true,
    ghost: data.ghost === true,
    classId: typeof data.class === "string" ? data.class : "",
    faction: typeof data.faction === "string" ? data.faction : "",
  };
}

const DEMO_STEPS = 56;

function simulate(step: number): CharacterState {
  const s = step % DEMO_STEPS;
  const leveled = s >= 29;
  return {
    level: leveled ? 24 : 23,
    xp: s < 5 ? 15200 : s < 17 ? 16350 : s < 29 ? 17500 : s < 36 ? 320 : 960,
    xpMax: leveled ? 22400 : 21300,
    rested: s >= 17 && s < 29,
    money: 123456 + (s >= 11 ? 275 : 0) - (s >= 23 ? 1500 : 0),
    dead: s >= 42 && s < 48,
    ghost: s >= 48,
    classId: "HUNTER",
    faction: "Horde",
  };
}

const POLL_MS = 300;
const WAIT_MS = 400;
const RETRY_EVERY = 5;
const OFFLINE_AFTER = 3;
const GRACE_MS = 15000;

function main(): void {
  let source = "";
  let tick = 0;
  let failures = 0;
  let loading = false;
  let stopped = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let lastFrame = "";
  let lastIds = "";
  let lastNote = "";
  let shown: CharacterState | null = null;
  let gain: GainAnimation | null = null;
  let levelUp = -1;
  let coins: CoinAnimation | null = null;
  let live = false;
  let demo = false;
  let polling = false;
  let lastGood = 0;
  let demoStep = 0;

  const report = (err: unknown) =>
    console.error(`${APP}: ${err instanceof Error ? err.message : String(err)}`);

  function post(elements: Element[]): Promise<unknown> {
    return fetch(`${API}/display/draw`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ application_name: APP, priority: 50, elements }),
    }).then((response) => response.text());
  }

  const known: Record<string, Element> = {};

  function hidden(id: string): Element {
    return Object.assign({}, known[id], { x: -300, y: -300 });
  }

  function backNote(note: string): Element {
    return { id: "link", type: "text", text: note, font: "small", color: WHITE, x: 80, y: 40, align: "center", display: "back" };
  }

  async function draw(elements: Element[], note: string): Promise<void> {
    const next = JSON.stringify(elements);
    if (next === lastFrame && note === lastNote) return;

    const present: Record<string, boolean> = {};
    for (const element of elements) present[String(element.id)] = true;
    const ids = Object.keys(present).join(",");
    let batch = elements;
    if (ids !== lastIds) {
      batch = elements.concat(Object.keys(known).filter((id) => !present[id]).map(hidden));
    }
    for (const element of elements) known[String(element.id)] = element;
    if (note !== lastNote) batch = batch.concat([backNote(note)]);
    await post(batch);
    lastIds = ids;
    lastFrame = next;
    lastNote = note;
  }

  function characterFrame(state: CharacterState): Element[] {
    if (state.dead || state.ghost) return deathScreen(state, tick);
    if (levelUp >= 0) return levelUpScreen(state, levelUp);
    return card(state, gain, coins);
  }

  function react(state: CharacterState): void {
    const before = shown;
    shown = state;
    if (!before || state.dead || state.ghost || before.classId !== state.classId) return;
    if (state.money !== before.money) coins = { from: before.money, step: 0 };
    if (state.level > before.level) {
      levelUp = 0;
      gain = null;
    } else if (state.level === before.level && state.xp > before.xp && levelUp < 0) {
      gain = { amount: state.xp - before.xp, from: xpPixels(before), step: 0 };
    }
  }

  function animate(): boolean {
    if (levelUp >= 0) {
      levelUp = levelUp + 1 < LEVEL_UP_FRAMES ? levelUp + 1 : -1;
      return true;
    }
    let playing = false;
    if (gain) {
      gain.step += 1;
      if (gain.step >= GAIN_GROW + GAIN_HOLD) gain = null;
      playing = true;
    }
    if (coins) {
      coins.step += 1;
      if (coins.step >= COIN_FRAMES) coins = null;
      playing = true;
    }
    return playing;
  }

  function forget(): void {
    shown = null;
    gain = null;
    coins = null;
    levelUp = -1;
  }

  function poll(): void {
    if (polling || source === "") return;
    polling = true;
    fetch(source)
      .then((response) => response.text())
      .then(parse, () => null)
      .then((state) => {
        polling = false;
        if (stopped) return;
        if (!state) {
          failures += 1;
          if (live && Date.now() - lastGood > GRACE_MS) {
            live = false;
            forget();
          }
          return;
        }
        failures = 0;
        lastGood = Date.now();
        if (!live || demo) forget();
        live = true;
        demo = false;
        react(state);
      });
  }

  function waiting(): Element[] {
    if (source === "") return waitingScreen(tick, "No companion", "press for demo");
    if (failures < OFFLINE_AFTER) return waitingScreen(tick, `Connecting${"...".slice(0, tick % 4)}`, " ");
    return waitingScreen(tick, "Realm offline", "press for demo");
  }

  async function cycle(): Promise<void> {
    timer = undefined;
    tick += 1;
    const playing = animate();
    let delay = POLL_MS;

    if (live) {
      if (!playing) poll();
    } else {
      if (tick % RETRY_EVERY === 0) void loadSettings();
      if (tick % RETRY_EVERY === 1) poll();
      if (demo && !playing) {
        if (demoStep % DEMO_STEPS === 0) forget();
        react(simulate(demoStep));
        demoStep += 1;
      }
      delay = demo ? POLL_MS : WAIT_MS;
    }

    const animating = levelUp >= 0 || gain !== null || coins !== null;
    const work =
      shown && (live || demo)
        ? draw(characterFrame(shown), live ? "Live from the game" : "Demo")
        : draw(waiting(), source === "" ? "Open Hero Bars on the Mac" : "Companion not found");
    await work.catch(report);
    if (!stopped) timer = setTimeout(() => void cycle(), animating ? FRAME_MS : delay);
  }

  async function loadSettings(): Promise<void> {
    if (loading) return;
    loading = true;
    try {
      const response = await fetch(`${API}/apps/settings?app_id=${APP}`);
      const doc = JSON.parse(await response.text()) as { values?: { source_url?: unknown } };
      const url = doc.values?.source_url;
      if (typeof url === "string" && url !== source) {
        source = url;
        failures = 0;
      }
    } catch (err) {
      report(err);
    }
    loading = false;
  }

  async function start(): Promise<void> {
    await loadSettings();
    if (!stopped) await cycle();
  }

  void start().catch(report);

  const unbind = listen("input", (event) => {
    if (stopped || event.action !== "short") return;

    if (event.key === "back") {
      stopped = true;
      if (timer !== undefined) clearTimeout(timer);
      setTimeout(unbind, 0);
      return;
    }

    if ((event.key === "ok" || event.key === "start") && !live) {
      demo = !demo;
      demoStep = 0;
      forget();
    }
  });
}

main();
