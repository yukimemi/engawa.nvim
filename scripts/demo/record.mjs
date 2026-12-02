#!/usr/bin/env node
// Automated GIF recorder for engawa.nvim using real Neovim + isolated loopback
// Engawa nodes rendered through ttyd, headless Chromium/Chrome, and FFmpeg.
//
// Usage:
//   node scripts/demo/record.mjs [output_path]
//
// Environment variables:
//   ENGAWA_BIN   Optional path to the engawa executable
//   CHROME_BIN   Optional path to Chrome, Chromium, or Edge

import { spawn, spawnSync } from "node:child_process";
import fs from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..", "..");
const initLua = path.join(__dirname, "init.lua");
const outputPath = path.resolve(process.argv[2] || path.join(repoRoot, "assets", "demo.gif"));

const VIEWPORT_WIDTH = 1200;
const VIEWPORT_HEIGHT = 720;
const BG_COLOR = "#1c1c1c";

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function commandExists(cmd) {
  const probe = process.platform === "win32" ? "where" : "which";
  const res = spawnSync(probe, [cmd], { stdio: "ignore" });
  return res.status === 0;
}

function findChrome() {
  if (process.env.CHROME_BIN && fs.existsSync(process.env.CHROME_BIN)) {
    return process.env.CHROME_BIN;
  }
  const candidates =
    process.platform === "win32"
      ? [
          path.join(process.env.ProgramFiles || "C:\\Program Files", "Google", "Chrome", "Application", "chrome.exe"),
          path.join(
            process.env["ProgramFiles(x86)"] || "C:\\Program Files (x86)",
            "Google",
            "Chrome",
            "Application",
            "chrome.exe",
          ),
          path.join(process.env.LOCALAPPDATA || "", "Google", "Chrome", "Application", "chrome.exe"),
          path.join(
            process.env["ProgramFiles(x86)"] || "C:\\Program Files (x86)",
            "Microsoft",
            "Edge",
            "Application",
            "msedge.exe",
          ),
          path.join(process.env.ProgramFiles || "C:\\Program Files", "Microsoft", "Edge", "Application", "msedge.exe"),
        ]
      : process.platform === "darwin"
        ? [
            "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            "/Applications/Chromium.app/Contents/MacOS/Chromium",
            "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
          ]
        : [
            "/usr/bin/google-chrome",
            "/usr/bin/google-chrome-stable",
            "/usr/bin/chromium",
            "/usr/bin/chromium-browser",
          ];

  for (const candidate of candidates) {
    if (candidate && fs.existsSync(candidate)) {
      return candidate;
    }
  }
  for (const name of ["google-chrome", "chromium", "chromium-browser", "chrome"]) {
    if (commandExists(name)) {
      return name;
    }
  }
  return null;
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.unref();
    server.on("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

async function waitForHttp(url, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(url);
      if (res.ok) {
        return true;
      }
    } catch {
      // Retry until ready.
    }
    await sleep(120);
  }
  throw new Error(`Timed out waiting for ${url}`);
}

function readState(stateFile) {
  try {
    return JSON.parse(fs.readFileSync(stateFile, "utf8"));
  } catch {
    return null;
  }
}

async function waitForState(stateFile, description, predicate, timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  let last = null;
  while (Date.now() < deadline) {
    const st = readState(stateFile);
    if (st) {
      last = st;
      if (predicate(st)) {
        return st;
      }
    }
    await sleep(80);
  }
  throw new Error(`Timed out waiting for ${description}. Last state: ${JSON.stringify(last)}`);
}

async function connectCdp(cdpPort) {
  const deadline = Date.now() + 15000;
  let wsUrl = null;
  while (Date.now() < deadline) {
    try {
      const list = await (
        await fetch(`http://127.0.0.1:${cdpPort}/json/list`, {
          signal: AbortSignal.timeout(Math.max(1, deadline - Date.now())),
        })
      ).json();
      const page = list.find((t) => t.type === "page" && t.webSocketDebuggerUrl);
      if (page) {
        wsUrl = page.webSocketDebuggerUrl;
        break;
      }
    } catch {
      // Retry until CDP is listening.
    }
    await sleep(120);
  }
  if (!wsUrl) {
    throw new Error("Chrome DevTools Protocol endpoint did not become ready");
  }

  const ws = new WebSocket(wsUrl);
  try {
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("CDP connection timed out")), 15000);
      ws.onopen = () => {
        clearTimeout(timer);
        resolve();
      };
      ws.onerror = ws.onclose = () => {
        clearTimeout(timer);
        reject(new Error("CDP connection failed"));
      };
    });
  } catch (err) {
    ws.close();
    throw err;
  }

  let nextId = 0;
  const pending = new Map();
  function failPending() {
    for (const { reject, timer } of pending.values()) {
      clearTimeout(timer);
      reject(new Error("CDP connection lost"));
    }
    pending.clear();
  }
  ws.onclose = ws.onerror = failPending;
  ws.onmessage = (event) => {
    const msg = JSON.parse(event.data);
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject, timer } = pending.get(msg.id);
      clearTimeout(timer);
      pending.delete(msg.id);
      if (msg.error) {
        reject(new Error(`CDP ${msg.error.code}: ${msg.error.message}`));
      } else {
        resolve(msg.result);
      }
    }
  };

  function send(method, params = {}) {
    return new Promise((resolve, reject) => {
      if (ws.readyState !== WebSocket.OPEN) {
        reject(new Error("CDP connection is not open"));
        return;
      }
      const id = ++nextId;
      const timer = setTimeout(() => {
        pending.delete(id);
        reject(new Error(`CDP ${method} timed out`));
      }, 15000);
      pending.set(id, { resolve, reject, timer });
      try {
        ws.send(JSON.stringify({ id, method, params }));
      } catch (err) {
        clearTimeout(timer);
        pending.delete(id);
        reject(err);
      }
    });
  }

  return { ws, send };
}

function killProcessTree(proc) {
  if (!proc || proc.exitCode !== null || !proc.pid) {
    return;
  }
  try {
    if (process.platform === "win32") {
      spawnSync("taskkill", ["/PID", String(proc.pid), "/T", "/F"], { stdio: "ignore" });
    } else {
      proc.kill("SIGTERM");
    }
  } catch {
    // Ignore cleanup errors.
  }
}

async function main() {
  for (const bin of ["nvim", "ttyd", "ffmpeg"]) {
    if (!commandExists(bin)) {
      throw new Error(`Required executable not found on PATH: ${bin}`);
    }
  }
  const engawaBin = process.env.ENGAWA_BIN || (commandExists("engawa") ? "engawa" : null);
  if (!engawaBin) {
    throw new Error("engawa executable not found; install engawa-chat or set ENGAWA_BIN");
  }
  const chromeBin = findChrome();
  if (!chromeBin) {
    throw new Error("Chrome, Chromium, or Edge executable not found; set CHROME_BIN");
  }

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "engawa-demo-rec-"));
  const framesDir = path.join(tmpDir, "frames");
  fs.mkdirSync(framesDir, { recursive: true });
  const stateFile = path.join(tmpDir, "state.json");
  const chromeProfile = path.join(tmpDir, "chrome-profile");
  // Prevent an OS password probe when starting a fresh Chromium profile on Windows.
  if (process.platform === "win32") {
    fs.mkdirSync(chromeProfile);
    fs.writeFileSync(path.join(chromeProfile, "Local State"), JSON.stringify({
      password_manager: { os_password_blank: false, os_password_last_changed: "9223372036854775807" },
    }));
  }

  const ttydPort = await getFreePort();
  const cdpPort = await getFreePort();

  let ttydProc = null;
  let chromeProc = null;
  let cdpWs = null;

  try {
    const fontFamily =
      "'PlemolJP Console NF', 'UDEV Gothic NF', 'Cascadia Mono', 'JetBrains Mono', 'DejaVu Sans Mono', 'Noto Sans Mono CJK JP', Consolas, monospace";

    const ttydEnv = {
      ...process.env,
      LANG: "en_US.UTF-8",
      LC_ALL: "en_US.UTF-8",
      ENGAWA_BIN: engawaBin,
      ENGAWA_DEMO_STATE_FILE: stateFile,
    };

    ttydProc = spawn(
      "ttyd",
      [
        "-W",
        "-i",
        "127.0.0.1",
        "-p",
        String(ttydPort),
        "-t",
        "fontSize=18",
        "-t",
        `fontFamily=${JSON.stringify(fontFamily)}`,
        "-t",
        "rendererType=canvas",
        "-t",
        "scrollback=0",
        "-t",
        "disableLeaveAlert=true",
        "-t",
        `theme=${JSON.stringify({ background: BG_COLOR })}`,
        "nvim",
        "--clean",
        "-u",
        initLua,
      ],
      { cwd: repoRoot, env: ttydEnv, stdio: ["ignore", "pipe", "pipe"] },
    );

    let ttydStderr = "";
    ttydProc.stderr.on("data", (chunk) => {
      ttydStderr += chunk.toString();
    });

    await waitForHttp(`http://127.0.0.1:${ttydPort}/`, 15000);

    chromeProc = spawn(
      chromeBin,
      [
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--disable-extensions",
        "--disable-background-networking",
        `--remote-debugging-port=${cdpPort}`,
        `--user-data-dir=${chromeProfile}`,
        `--window-size=${VIEWPORT_WIDTH},${VIEWPORT_HEIGHT}`,
        "--force-device-scale-factor=1",
        "about:blank",
      ],
      { stdio: ["ignore", "pipe", "pipe"] },
    );

    const cdp = await connectCdp(cdpPort);
    cdpWs = cdp.ws;
    const { send } = cdp;

    await send("Emulation.setDeviceMetricsOverride", {
      width: VIEWPORT_WIDTH,
      height: VIEWPORT_HEIGHT,
      deviceScaleFactor: 1,
      mobile: false,
    });
    await send("Page.navigate", { url: `http://127.0.0.1:${ttydPort}/` });

    // Wait for isolated loopback peers and initial Neovim workspace to become ready.
    await waitForState(stateFile, "isolated demo fixture startup", (st) => st.ready === true, 30000);
    await sleep(600);

    // Hide xterm scrollbar and add clean symmetrical padding matching retrobox background.
    await send("Runtime.evaluate", {
      expression: `(() => {
        const style = document.createElement('style');
        style.textContent = [
          'html, body { margin: 0; padding: 0; overflow: hidden; background: ${BG_COLOR} !important; }',
          '#terminal-container { box-sizing: border-box !important; padding: 12px 14px !important; background: ${BG_COLOR} !important; width: 100vw !important; height: 100vh !important; }',
          '.xterm-viewport { overflow: hidden !important; background-color: ${BG_COLOR} !important; }',
          '.xterm-screen { background-color: ${BG_COLOR} !important; }',
        ].join('\\n');
        document.head.appendChild(style);
        window.dispatchEvent(new Event('resize'));
      })()`,
    });

    // Make xterm re-measure cell size with the resolved font, not a fallback
    // measured before the font was available.
    const fontCheck = await send("Runtime.evaluate", {
      awaitPromise: true,
      returnByValue: true,
      expression: `(async () => {
        const family = ${JSON.stringify(fontFamily)};
        const term = window.term;
        if (!term) throw new Error('window.term is not available; cannot re-measure font');
        await Promise.all([
          document.fonts.load('18px ' + family, 'iW\u3042\u2500'),
          document.fonts.ready,
        ]);
        term.options.fontFamily = 'monospace';
        term.options.fontFamily = family;
        window.dispatchEvent(new Event('resize'));
        await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
        const ctx = document.createElement('canvas').getContext('2d');
        ctx.font = '18px ' + family;
        const narrow = ctx.measureText('iiii').width;
        return {
          narrow,
          wide: ctx.measureText('WWWW').width,
          glyphWidth: narrow / 4,
          cjkWidth: ctx.measureText('日').width,
          cellWidth: document.querySelector('.xterm-screen').getBoundingClientRect().width / term.cols,
          rows: term.rows,
          cols: term.cols,
        };
      })()`,
    });
    if (fontCheck.exceptionDetails) {
      throw new Error(`font readiness failed: ${JSON.stringify(fontCheck.exceptionDetails)}`);
    }
    const { narrow, wide, glyphWidth, cjkWidth, cellWidth, rows, cols } = fontCheck.result.value;
    console.log(`[font] iiii=${narrow} WWWW=${wide} glyphWidth=${glyphWidth} cjkWidth=${cjkWidth} cellWidth=${cellWidth} rows=${rows} cols=${cols}`);
    if (Math.abs(narrow - wide) > 0.5) {
      throw new Error(`font stack did not resolve to a monospace font (iiii=${narrow}, WWWW=${wide})`);
    }
    await sleep(450);

    // Focus the terminal canvas before dispatching keyboard input.
    await send("Input.dispatchMouseEvent", {
      type: "mousePressed",
      x: Math.floor(VIEWPORT_WIDTH / 2),
      y: Math.floor(VIEWPORT_HEIGHT / 2),
      button: "left",
      clickCount: 1,
    });
    await send("Input.dispatchMouseEvent", {
      type: "mouseReleased",
      x: Math.floor(VIEWPORT_WIDTH / 2),
      y: Math.floor(VIEWPORT_HEIGHT / 2),
      button: "left",
      clickCount: 1,
    });
    await sleep(200);

    const frames = [];
    async function capture(durationSec, settleMs = 60) {
      if (settleMs > 0) {
        await sleep(settleMs);
      }
      const { data } = await send("Page.captureScreenshot", { format: "png" });
      const idx = String(frames.length).padStart(4, "0");
      const file = path.join(framesDir, `frame_${idx}.png`);
      fs.writeFileSync(file, Buffer.from(data, "base64"));
      frames.push({ file, duration: durationSec });
    }

    async function pressSpecial(key, code, windowsVirtualKeyCode) {
      await send("Input.dispatchKeyEvent", {
        type: "rawKeyDown",
        key,
        code,
        windowsVirtualKeyCode,
        nativeVirtualKeyCode: windowsVirtualKeyCode,
      });
      if (key === "Enter") {
        await send("Input.dispatchKeyEvent", {
          type: "char",
          key,
          code,
          text: "\r",
          unmodifiedText: "\r",
          windowsVirtualKeyCode,
          nativeVirtualKeyCode: windowsVirtualKeyCode,
        });
      }
      await send("Input.dispatchKeyEvent", {
        type: "keyUp",
        key,
        code,
        windowsVirtualKeyCode,
        nativeVirtualKeyCode: windowsVirtualKeyCode,
      });
    }

    async function typeText(text, charDurationSec = 0.065) {
      for (const ch of text) {
        await send("Input.insertText", { text: ch });
        await capture(charDurationSec, 45);
      }
    }

    // Scene 1: Show clean Neovim workspace before opening :Engawa.
    await capture(1.0, 120);

    // Type :Engawa and execute.
    await typeText(":Engawa", 0.085);
    await capture(0.35, 60);
    await pressSpecial("Enter", "Enter", 13);

    // Scene 2: Wait for :Engawa room list with active room indicator.
    const listState = await waitForState(
      stateFile,
      "Engawa room list with #engawa-dev active",
      (st) => st.room_list_active === true && typeof st.target_room_row === "number",
      20000,
    );
    await capture(1.5, 200);

    // Move down with j until the cursor rests on #engawa-dev.
    let currentRow = listState.cursor_row || 1;
    const targetRow = listState.target_room_row;
    while (currentRow < targetRow) {
      await send("Input.insertText", { text: "j" });
      const next = await waitForState(
        stateFile,
        `cursor moving past row ${currentRow}`,
        (st) => typeof st.cursor_row === "number" && st.cursor_row > currentRow,
        4000,
      );
      currentRow = next.cursor_row;
      // Pause noticeably when stepping onto room lines, move briskly past header lines.
      const stepDur = currentRow >= targetRow - 6 ? 0.14 : 0.06;
      await capture(stepDur, 50);
    }
    await capture(1.0, 120);

    // Scene 3: Press Enter to join #engawa-dev and show stacked chat history.
    await pressSpecial("Enter", "Enter", 13);
    await waitForState(stateFile, "stacked chat room view", (st) => st.in_room === true, 15000);
    await capture(2.4, 250);

    // Scene 4: Press i to open the multiline floating composer.
    await send("Input.insertText", { text: "i" });
    await waitForState(stateFile, "multiline composer window", (st) => st.composer_open === true, 8000);
    await capture(0.65, 180);

    await typeText("Just joined from :Engawa!", 0.055);
    await capture(0.25, 60);
    await pressSpecial("Enter", "Enter", 13);
    await capture(0.35, 80);
    await typeText("Multiline compose feels great @ren", 0.055);
    await capture(1.1, 140);

    // Scene 5: Press Escape for Normal mode, then Enter to send.
    await pressSpecial("Escape", "Escape", 27);
    await waitForState(stateFile, "Normal mode in composer", (st) => st.mode === "n", 6000);
    await capture(0.55, 120);

    await pressSpecial("Enter", "Enter", 13);
    await waitForState(
      stateFile,
      "own multiline message rendered in stacked chat",
      (st) => st.composer_open === false && st.own_message_visible === true,
      15000,
    );
    await capture(0.95, 220);

    // Scene 6: Wait for live loopback reply from hana and hold final frame.
    await waitForState(stateFile, "live loopback peer reply", (st) => st.reply_visible === true, 15000);
    await capture(2.7, 250);

    // Close Neovim cleanly so VimLeavePre stops loopback peers and deletes temp data.
    await send("Input.insertText", { text: ":qa!" });
    await pressSpecial("Enter", "Enter", 13);
    await sleep(500);

    // Build FFmpeg concat list (duplicate final frame line per FFmpeg concat spec).
    const concatPath = path.join(tmpDir, "frames.txt");
    const concatLines = [];
    for (const f of frames) {
      const normalized = f.file.replace(/\\/g, "/");
      concatLines.push(`file '${normalized}'`);
      concatLines.push(`duration ${f.duration.toFixed(3)}`);
    }
    if (frames.length > 0) {
      concatLines.push(`file '${frames[frames.length - 1].file.replace(/\\/g, "/")}'`);
    }
    fs.writeFileSync(concatPath, concatLines.join("\n") + "\n", "utf8");

    fs.mkdirSync(path.dirname(outputPath), { recursive: true });
    const palettePath = path.join(tmpDir, "palette.png");

    const pass1 = spawnSync(
      "ffmpeg",
      [
        "-y",
        "-f",
        "concat",
        "-safe",
        "0",
        "-i",
        concatPath,
        "-vf",
        "palettegen=max_colors=128:stats_mode=diff:reserve_transparent=0",
        palettePath,
      ],
      { encoding: "utf8" },
    );
    if (pass1.status !== 0) {
      throw new Error(`ffmpeg palettegen failed:\n${pass1.stderr}`);
    }

    const pass2 = spawnSync(
      "ffmpeg",
      [
        "-y",
        "-f",
        "concat",
        "-safe",
        "0",
        "-i",
        concatPath,
        "-i",
        palettePath,
        "-lavfi",
        "paletteuse=dither=sierra2_4a:diff_mode=rectangle",
        "-loop",
        "0",
        outputPath,
      ],
      { encoding: "utf8" },
    );
    if (pass2.status !== 0) {
      throw new Error(`ffmpeg paletteuse failed:\n${pass2.stderr}`);
    }

    const totalSec = frames.reduce((acc, f) => acc + f.duration, 0);
    const bytes = fs.statSync(outputPath).size;
    console.log(
      `Recorded ${outputPath} (${VIEWPORT_WIDTH}x${VIEWPORT_HEIGHT}, ${frames.length} frames, ${totalSec.toFixed(1)}s, ${(bytes / 1024).toFixed(1)} KiB)`,
    );
    if (ttydStderr.trim()) {
      console.error(`[ttyd stderr]\n${ttydStderr.trim()}`);
    }
  } finally {
    try {
      if (cdpWs) {
        cdpWs.close();
      }
    } catch {
      // Ignore.
    }
    killProcessTree(chromeProc);
    killProcessTree(ttydProc);
    await sleep(500);
    fs.rmSync(tmpDir, { recursive: true, force: true, maxRetries: 15, retryDelay: 200 });
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
