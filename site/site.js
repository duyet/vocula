// Everything that moves on these pages. No libraries, and no request to any other server.
// The drop, the fork and their numbers come from the app: app/Sources/Shared/Motion.swift and VoiceOrb.swift.
(() => {
  "use strict";
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const dark = matchMedia("(prefers-color-scheme: dark)");
  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
  const css = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

  function make(tag, attributes = {}, ...children) {
    const element = document.createElement(tag);
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
    element.append(...children);
    return element;
  }

  const ICONS = {
    play: '<path d="M7 4.6v14.8c0 .8.9 1.3 1.6.8l11-7.4a1 1 0 0 0 0-1.6l-11-7.4c-.7-.5-1.6 0-1.6.8z"/>',
    stop: '<rect x="5.5" y="5.5" width="13" height="13" rx="2.5"/>',
  };
  function icon(name) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("aria-hidden", "true");
    svg.innerHTML = ICONS[name];
    return svg;
  }

  // MARK: The drop

  const POINTS = 72;
  const MODES = [2, 3, 4, 5, 6];
  const RATES = MODES.map((n) => 3.4 * Math.sqrt((n * (n * n - 1)) / 6));
  const PHASES = MODES.map((_, index) => index * 2.1);
  const turn = (steps) => [Math.cos((steps / POINTS) * 2 * Math.PI), Math.sin((steps / POINTS) * 2 * Math.PI)];
  const CIRCLE = Array.from({ length: POINTS }, (_, point) => turn(point));
  const WAVES = MODES.map((n) => CIRCLE.map((_, point) => turn(n * point)));

  /** A drop of liquid that wobbles in five ways at once, pushed by the loudness of the speech. */
  class Drop {
    out = MODES.map(() => 0);
    speed = MODES.map(() => 0);
    edge = new Float64Array(POINTS);
    level = 0;
    radius = 1;
    growth = 0;
    time = 0;

    step(seconds, heard) {
      if (seconds <= 0) return;
      this.time += seconds * (0.55 + heard * 1.5);
      const change = heard - this.level;
      this.level += change * Math.min(1, seconds * 22);
      const steps = Math.ceil(seconds / 0.006);
      const h = seconds / steps;
      MODES.forEach((n, mode) => {
        const rate = RATES[mode], phase = PHASES[mode];
        const push = change * 3 + heard * Math.sin(this.time * rate * 1.2 + phase) * 0.5 + 0.05 * Math.sin(this.time * 0.8 + phase);
        const force = (push * rate * rate * 0.085) / ((n - 1) * Math.sqrt(n - 1));
        for (let i = 0; i < steps; i++) {
          this.speed[mode] += (force - rate * rate * this.out[mode] - 2 * (0.9 + n * 0.45) * this.speed[mode]) * h;
          this.out[mode] += this.speed[mode] * h;
        }
        this.out[mode] = Math.min(0.16, Math.max(-0.16, this.out[mode]));
      });
      for (let i = 0; i < steps; i++) {
        this.growth += (170 * (1 + this.level * 0.13 - this.radius) - 13 * this.growth) * h;
        this.radius += this.growth * h;
      }
      this.edge.fill(0);
      MODES.forEach((_, mode) => {
        const phase = PHASES[mode] + this.time * 0.12;
        const across = this.out[mode] * Math.cos(phase), along = this.out[mode] * Math.sin(phase);
        for (let point = 0; point < POINTS; point++) {
          this.edge[point] += across * WAVES[mode][point][0] - along * WAVES[mode][point][1];
        }
      });
    }

    /** A tap sets it wobbling. */
    poke() {
      MODES.forEach((_, mode) => { this.speed[mode] += (mode % 2 ? -0.06 : 0.06) * RATES[mode]; });
      this.growth += 0.5;
    }
  }

  // A body, and five lights that wander through it.
  const PALETTES = {
    blue: ["#1f74f2", "217,239,255", "10,47,143", "255,183,154", "108,190,255", "20,92,232"],
    green: ["#2f9a86", "228,247,216", "12,74,82", "242,207,122", "130,214,190", "24,118,112"],
  };

  /** Runs while its canvas is on screen and the page is looked at, and never with reduced motion. */
  function animate(canvas, draw) {
    let seen = false, frame = 0, last = 0;
    const size = () => {
      const scale = Math.min(2, devicePixelRatio || 1);
      const width = Math.round(canvas.clientWidth * scale), height = Math.round(canvas.clientHeight * scale);
      if (!width || !height) return;
      if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
      draw(0);
    };
    const tick = (now) => {
      frame = requestAnimationFrame(tick);
      const passed = Math.min(0.05, (now - last) / 1000);
      last = now;
      draw(passed);
    };
    const settle = () => {
      const run = seen && !document.hidden && !still.matches;
      if (run && !frame) { last = performance.now(); frame = requestAnimationFrame(tick); }
      if (!run && frame) { cancelAnimationFrame(frame); frame = 0; }
      if (still.matches) draw(0);
    };
    new ResizeObserver(size).observe(canvas);
    new IntersectionObserver((entries) => { seen = entries.at(-1).isIntersecting; settle(); }).observe(canvas);
    document.addEventListener("visibilitychange", settle);
    still.addEventListener("change", settle);
    dark.addEventListener("change", () => draw(0));
    return () => { if (!frame) draw(0); };
  }

  /** `form` goes from 0, a grey drop, to 1, a voice with enough to go on. */
  function orb(canvas, { level = () => 0, form = 1 } = {}) {
    const context = canvas.getContext("2d");
    const [body, ...lights] = PALETTES[canvas.dataset.orb] ?? PALETTES.blue;
    const drop = new Drop();
    let now = form;
    const api = { target: form, poke: () => drop.poke(), from(start) { now = start; } };

    function outline(x, y, radius, stretch = 1) {
      const at = (index) => {
        const place = index % POINTS, reach = radius * (1 + drop.edge[place] * stretch);
        return [x + reach * CIRCLE[place][0], y + reach * CIRCLE[place][1]];
      };
      const path = new Path2D();
      let last = at(0);
      for (let index = 1; index <= POINTS + 1; index++) {
        const next = at(index), middle = [(last[0] + next[0]) / 2, (last[1] + next[1]) / 2];
        if (index === 1) path.moveTo(...middle); else path.quadraticCurveTo(...last, ...middle);
        last = next;
      }
      path.closePath();
      return path;
    }

    function light(x, y, radius, stops) {
      const gradient = context.createRadialGradient(x, y, 0, x, y, radius);
      for (const [place, color] of stops) gradient.addColorStop(place, color);
      context.fillStyle = gradient;
      context.fillRect(0, 0, canvas.width, canvas.height);
    }

    api.draw = animate(canvas, (passed) => {
      if (still.matches) now = api.target;
      else now += (api.target - now) * Math.min(1, passed * 5);
      drop.step(passed, still.matches ? 0 : level());
      const side = Math.min(canvas.width, canvas.height), x = canvas.width / 2, y = canvas.height / 2;
      if (!side) return;
      const radius = side * 0.355 * Math.min(1.24, Math.max(0.6, drop.radius));
      context.clearRect(0, 0, canvas.width, canvas.height);

      // Two pale shells swell out of it with the loudness.
      if (drop.level > 0.02) {
        for (const shell of [2, 1]) {
          context.globalAlpha = Math.max(0, Math.min(1, ((0.18 * drop.level) / shell) * now));
          context.fillStyle = body;
          context.fill(outline(x, y, Math.min(side * 0.49, radius * (1 + 0.13 * shell * drop.level)), 1 + shell * 0.7));
        }
        context.globalAlpha = 1;
      }

      context.save();
      context.clip(outline(x, y, radius));
      context.fillStyle = body;
      context.fillRect(0, 0, canvas.width, canvas.height);
      lights.forEach((color, i) => {
        const angle = drop.time * (0.5 + 0.13 * i) * (i % 2 ? -1 : 1) + (i * 2 * Math.PI) / 5;
        const away = radius * (0.52 + 0.2 * Math.sin(drop.time * 0.7 + i * 2) + drop.level * 0.12);
        light(x + away * Math.cos(angle), y + away * Math.sin(angle), radius * (0.95 + 0.18 * Math.sin(drop.time * 0.5 + i)),
          [[0, `rgba(${color},.95)`], [0.55, `rgba(${color},.43)`], [1, `rgba(${color},0)`]]);
      });
      if (now < 1) {
        context.globalAlpha = 1 - now;
        context.fillStyle = css("--orb-grey");
        context.fillRect(0, 0, canvas.width, canvas.height);
        context.globalAlpha = 1;
      }
      light(x - radius * 0.34, y - radius * 0.46, radius * 0.8,
        [[0, "rgba(255,255,255,.5)"], [0.55, "rgba(255,255,255,.22)"], [1, "rgba(255,255,255,0)"]]);
      const rim = Math.min(3.5 * (canvas.width / canvas.clientWidth || 1), Math.max(1, side * 0.014));
      context.lineWidth = rim;
      context.strokeStyle = "rgba(255,255,255,.34)";
      context.stroke(outline(x, y, radius - rim * 0.4));
      context.restore();
      canvas.parentElement.classList.add("drawn");
    });
    canvas.addEventListener("pointerdown", () => drop.poke());
    return api;
  }

  // MARK: The fork

  /** Two tuning forks of the same pitch: strike the first, and the second answers once the sound has reached it. */
  function fork(canvas, size) {
    const context = canvas.getContext("2d");
    const PITCH = 5, TURN = 2 * Math.PI * PITCH, h = 1 / 480, DELAY = 58;
    const BEND = Array.from({ length: 8 }, (_, point) => {
      const s = (point / 7) * 1.8751;
      return (Math.cosh(s) - Math.cos(s) - 0.7341 * (Math.sinh(s) - Math.sin(s))) / 2;
    });
    let struck = 0, struckSpeed = 0, answer = 0, answerSpeed = 0, tick = 64, count = 0, left = 0;
    const heard = new Float64Array(64), swings = new Float64Array(1024);
    const swing = () => Math.hypot(struck, struckSpeed / TURN);

    function step(seconds) {
      for (left += seconds; left >= h; left -= h) {
        const sound = heard[(tick - DELAY + 64) & 63];
        struckSpeed += (-TURN * TURN * struck - (2 / 0.9) * struckSpeed) * h;
        struck += struckSpeed * h;
        answerSpeed += (TURN * TURN * (0.1 * sound - answer) - (2 / 0.9) * answerSpeed) * h;
        answer += answerSpeed * h;
        heard[tick++ & 63] = struck;
        if (!(tick & 1)) swings[count++ & 1023] = swing();
      }
    }

    function prongs(out) {
      const y = (point) => 452 - (point / 7) * 220, path = new Path2D();
      path.moveTo(402 - out * BEND[7], y(7));
      for (let point = 6; point >= 0; point--) path.lineTo(402 - out * BEND[point], y(point));
      path.arcTo(402, 562, 512, 562, 110);
      path.arcTo(622, 562, 622, 452, 110);
      for (let point = 1; point <= 7; point++) path.lineTo(622 + out * BEND[point], y(point));
      return path;
    }

    function line(path, width, alpha = 1) {
      context.globalAlpha = alpha;
      context.lineWidth = width;
      context.stroke(path);
      context.globalAlpha = 1;
    }

    const draw = animate(canvas, (passed) => {
      step(still.matches ? 0 : passed);
      const scale = canvas.width / (canvas.clientWidth || 1), { width, height } = canvas;
      context.setTransform(1, 0, 0, 1, 0, 0);
      context.clearRect(0, 0, width, height);
      context.strokeStyle = css("--accent");
      context.lineCap = context.lineJoin = "round";
      context.setTransform(scale, 0, 0, scale, width / 2, height / 2);
      // Each ring left the tips when the prongs were furthest apart, and is as strong as they swung then.
      const speed = 210, reach = Math.hypot(width, height) / scale;
      for (let radius = ((count / 240) * speed) % (speed / PITCH); radius < reach; radius += speed / PITCH) {
        const ago = count - 1 - Math.floor((radius / speed) * 240);
        const strength = ago < 0 || radius / speed > 4.2 ? 0 : swings[ago & 1023];
        if (strength <= 0.012) continue;
        const ring = new Path2D();
        ring.arc(0, -size * 0.36, radius, 0, 2 * Math.PI);
        line(ring, 2, Math.min(1, ((0.5 * strength) / Math.sqrt(1 + radius / 70)) * Math.min(1, radius / (size * 0.4))));
      }
      context.scale(size / 652, size / 652);
      context.translate(-512, -514);
      const blur = swing();
      if (blur > 0.02) for (const side of [1, -1]) line(prongs(side * blur * 30), 88, 0.16 * Math.min(1, blur) + 0.03);
      line(prongs(struck * 30), 88);
      line(new Path2D("M512 562V796"), 88);
      for (const side of [-1, 1]) line(new Path2D(`M${512 + side * (250 + answer * 34)} 290v110`), 60);
      canvas.parentElement.classList.add("drawn");
    });
    return () => { if (swing() < 0.5 && !still.matches) { struckSpeed += TURN * 0.9; draw(); } };
  }

  // MARK: Speaking, with the browser's own voice

  const synth = window.speechSynthesis;
  const SCRIPTS = [
    [/[\u3040-\u30ff]/, "ja"], [/[\uac00-\ud7af]/, "ko"], [/[\u3400-\u9fff]/, "zh"], [/[\u0400-\u04ff]/, "ru"],
    [/[\u0600-\u06ff]/, "ar"], [/[\u0590-\u05ff]/, "he"], [/[\u0e00-\u0e7f]/, "th"], [/[\u0370-\u03ff]/, "el"],
    [/[\u0900-\u097f]/, "hi"], [/[\u1780-\u17ff]/, "km"], [/[\u0e80-\u0eff]/, "lo"], [/[\u1000-\u109f]/, "my"],
    [/[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]/i, "vi"],
  ];
  const detect = (text) => SCRIPTS.find(([script]) => script.test(text))?.[1] ?? "en";
  const base = (code) => code.toLowerCase().split(/[-_]/)[0];
  /** Only voices that live on this device: some browsers offer others, and send them the text. */
  const voices = () => (synth?.getVoices() ?? []).filter((voice) => voice.localService);
  const voiceFor = (lang) => {
    const own = voices().filter((voice) => base(voice.lang) === lang);
    return own.find((voice) => voice.default) ?? own.find((voice) => navigator.languages.includes(voice.lang)) ?? own[0];
  };

  /** The words of a text, with how long each should take, for browsers that do not say where they are. */
  function plan(text, lang) {
    const words = [];
    const add = (start, word) => {
      const dense = /[\u3040-\u9fff\uac00-\ud7af]/.test(word);
      const beats = Math.max(1, word.match(/[aeiouyà-ỹ]+/gi)?.length ?? (dense ? word.length : 1));
      const pause = /[.!?。！？]["”’)]*$/.test(word) ? 0.38 : /[,;:、，]$/.test(word) ? 0.16 : 0.02;
      words.push({ start, end: start + word.length, beats, length: 0.1 + word.length * (dense ? 0.17 : 0.055), pause });
    };
    for (const match of text.matchAll(/\S+/g)) {
      if (/[\u3040-\u9fff]/.test(match[0]) && window.Intl?.Segmenter) {
        for (const part of new Intl.Segmenter(lang, { granularity: "word" }).segment(match[0])) {
          if (part.isWordLike) add(match.index + part.index, part.segment);
        }
      } else if (/[\p{L}\p{N}]/u.test(match[0])) add(match.index, match[0]);
    }
    return words;
  }

  const LIT = { now: "now", coming: "coming" };
  const canLight = Boolean(window.CSS?.highlights && window.Highlight);

  /** The text of some elements, and where each letter of it stands on the page. */
  function collect(elements) {
    const pieces = [];
    let text = "";
    for (const element of elements) {
      if (text) text += /[.!?]\s*$/.test(text) ? " " : ". ";
      const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        // The same length, so that places in the text stay places on the page.
        pieces.push({ node: walker.currentNode, start: text.length });
        text += walker.currentNode.data.replace(/\s/g, " ");
      }
    }
    return {
      text,
      ranges(from, to) {
        return pieces.flatMap(({ node, start }) => {
          const a = Math.max(0, from - start), b = Math.min(node.length, to - start);
          if (a >= b) return [];
          const range = new Range();
          range.setStart(node, a);
          range.setEnd(node, b);
          return [range];
        });
      },
    };
  }

  const speaker = {
    now: null,

    /** `elements` hold the words, which light up as they are said. */
    say({ elements, lang, pitch = 1, onStart, onEnd }) {
      this.stop();
      const source = collect(elements);
      const words = plan(source.text, lang);
      if (!words.length) return;
      const voice = voiceFor(lang);
      const mine = (this.now = { source, words, index: 0, since: 0, started: false, exact: false, silent: !voice, onEnd });
      const begin = () => {
        if (this.now !== mine || mine.started) return;
        mine.started = true;
        mine.since = performance.now();
        onStart?.(mine);
        this.light();
        requestAnimationFrame(() => this.tick());
      };
      if (!voice) return begin();
      const utterance = new SpeechSynthesisUtterance(source.text);
      utterance.voice = voice;
      utterance.lang = voice.lang;
      utterance.pitch = pitch;
      utterance.onstart = begin;
      utterance.onboundary = (event) => {
        if (this.now !== mine || (event.name && event.name !== "word")) return;
        begin();
        const index = words.findLastIndex((word) => word.start <= event.charIndex);
        if (index < 0) return;
        if (index > 0) mine.exact = true;
        mine.index = index;
        mine.since = performance.now();
        this.light();
      };
      utterance.onend = () => { if (this.now === mine) this.stop(true); };
      utterance.onerror = () => { if (this.now === mine && !mine.silent) this.stop(true); };
      mine.utterance = utterance; // Chrome drops one that nothing else holds.
      synth.speak(utterance);
      // Some browsers list voices that never start. The words still run then, without sound.
      setTimeout(() => {
        if (this.now !== mine || mine.started) return;
        mine.silent = true;
        synth.cancel();
        begin();
      }, 2500);
    },

    stop(ended = false) {
      const mine = this.now;
      this.now = null;
      if (mine && !ended && !mine.silent) synth.cancel();
      if (canLight) for (const name of Object.values(LIT)) CSS.highlights.delete(name);
      mine?.onEnd?.(ended);
    },

    tick() {
      const mine = this.now;
      if (!mine?.started) return;
      if (!mine.exact) {
        const word = mine.words[mine.index], passed = (performance.now() - mine.since) / 1000;
        if (passed > word.length + word.pause) {
          if (mine.index < mine.words.length - 1) {
            mine.index++;
            mine.since = performance.now();
            this.light();
          } else if (mine.silent) return this.stop(true);
        }
      }
      requestAnimationFrame(() => this.tick());
    },

    light() {
      if (!canLight) return;
      const { source, words, index } = this.now, word = words[index];
      CSS.highlights.set(LIT.now, new Highlight(...source.ranges(word.start, word.end)));
      CSS.highlights.set(LIT.coming, new Highlight(...source.ranges(word.end, source.text.length)));
    },

    /** A browser does not hand over the sound of its voice, so the loudness is drawn from the words' syllables. */
    level() {
      const mine = this.now;
      if (!mine?.started) return 0;
      const word = mine.words[mine.index], part = (performance.now() - mine.since) / 1000 / word.length;
      if (part > 1) return 0;
      return 0.2 + 0.7 * Math.abs(Math.sin(Math.PI * word.beats * part)) * (0.75 + 0.25 * Math.sin(mine.index * 2.4));
    },
  };
  synth?.getVoices(); // Chrome loads its list only once asked.
  addEventListener("pagehide", () => speaker.stop());

  /** A button that starts something being said, and stops it. */
  function label(button, speaking, text) {
    button.replaceChildren(icon(speaking ? "stop" : "play"), make("span", {}, speaking ? "Stop" : text));
  }

  // MARK: The box where one types

  const box = $("#try");
  if (box) {
    const words = $("#words"), said = $("#said"), stage = $(".stage"), note = $("#voice-note"), button = $("#speak");
    const drop = orb($(".hero canvas"), { level: () => (speaker.now?.mine ? speaker.level() : 0) });
    const honest = note.textContent;
    let back = 0;
    // A voice gets its colours as the page opens, as it does in the app once it has been recorded.
    if (!still.matches) { drop.from(0); setTimeout(drop.poke, 500); }

    const LINES = JSON.parse($("#lines").textContent);
    const languages = $("#language");
    const names = new Intl.DisplayNames([], { type: "language", fallback: "code" });
    const fill = () => {
      const codes = [...new Set(voices().map((voice) => base(voice.lang)))];
      if (codes.length < 2) return;
      const options = codes.map((code) => [code, names.of(code)]).sort((a, b) => a[1].localeCompare(b[1]));
      const chosen = languages.value;
      languages.replaceChildren(new Option("Any language", "auto"), ...options.map(([code, name]) => new Option(name, code)));
      languages.value = codes.includes(chosen) ? chosen : "auto";
      languages.parentElement.hidden = false;
    };
    fill();
    synth?.addEventListener?.("voiceschanged", fill);

    const grow = () => {
      words.style.height = "auto";
      words.style.height = `${Math.min(words.scrollHeight, 220)}px`;
      button.disabled = !words.value.trim() && !speaker.now?.mine;
    };
    const rest = () => { stage.classList.remove("saying"); said.hidden = true; };

    function speak() {
      if (speaker.now?.mine) return speaker.stop();
      const text = words.value.trim();
      if (!text) return words.focus();
      clearTimeout(back);
      speaker.stop();
      said.textContent = text;
      said.hidden = false;
      said.dataset.size = text.length < 90 ? "l" : text.length < 200 ? "m" : "s";
      stage.classList.add("saying");
      const lang = languages.value === "auto" ? detect(text) : languages.value;
      said.lang = lang;
      speaker.say({
        elements: [said], lang, pitch: Number($("input[name=effect]:checked").value),
        onStart: ({ silent }) => {
          note.textContent = silent
            ? "This browser has no voice for this on your device, so the words run without sound."
            : honest;
        },
        onEnd: () => {
          label(button, false, "Speak");
          grow();
          back = setTimeout(rest, 3200);
        },
      });
      if (speaker.now) { speaker.now.mine = true; label(button, true); } else rest();
    }

    label(button, false, "Speak");
    button.addEventListener("click", speak);
    words.addEventListener("input", grow);
    words.addEventListener("keydown", (event) => {
      if (event.key !== "Enter" || event.shiftKey || event.altKey || event.isComposing) return;
      event.preventDefault();
      if (!speaker.now?.mine) speak();
    });
    $("#shuffle").addEventListener("click", () => {
      const others = LINES.filter((line) => line !== words.value);
      words.value = others[Math.floor(Math.random() * others.length)];
      grow();
      if (speaker.now?.mine) speaker.stop();
      speak();
    });
    for (const effect of $$("input[name=effect]")) {
      effect.addEventListener("change", () => { if (words.value.trim()) { speaker.stop(); speak(); } });
    }
    grow();
  }

  // MARK: The page, read aloud

  const player = { element: null, orb: null };
  function showPlayer(button) {
    if (!player.element) {
      const canvas = make("canvas", { "data-orb": "blue", "aria-hidden": "true" });
      const stop = make("button", { type: "button", class: "pill small" }, icon("stop"), "Stop");
      stop.addEventListener("click", () => speaker.stop());
      player.text = make("span");
      player.element = make("div", { class: "player", role: "status" }, make("span", { class: "orb" }, canvas), player.text, stop);
      document.body.append(player.element);
      orb(canvas, { level: () => speaker.level() });
    }
    player.element.hidden = false;
    player.button = button;
  }

  function hear(button, text, options) {
    label(button, false, text);
    button.addEventListener("click", () => {
      if (player.button === button && speaker.now) return speaker.stop();
      speaker.say({
        ...options(),
        onStart: ({ silent }) => {
          player.text.textContent = silent ? "No voice for this on your device, so no sound" : "Your browser’s voice";
        },
        onEnd: () => {
          label(button, false, text);
          player.element.hidden = true;
        },
      });
      showPlayer(button);
      label(button, true);
    });
  }

  for (const head of $$("[data-hear]")) {
    const title = $("h2", head);
    const button = make("button", { type: "button", class: "hear", "aria-label": `Hear “${title.textContent.trim()}”` });
    const parts = $$("h2, p", head);
    head.append(button);
    hear(button, "Hear this", () => ({ elements: parts, lang: "en" }));
  }

  // MARK: Languages

  const sample = $("#sample");
  for (const name of $$("[data-line]")) {
    const button = make("button", { type: "button", lang: name.lang, class: "language" }, name.textContent);
    name.replaceWith(button);
    button.addEventListener("click", () => {
      sample.lang = button.lang;
      sample.textContent = name.dataset.line;
      for (const other of $$(".language")) other.setAttribute("aria-pressed", other === button);
      speaker.say({
        elements: [sample], lang: button.lang,
        onStart: ({ silent }) => { player.text.textContent = silent ? "No voice for this on your device, so no sound" : "Your browser’s voice"; },
        onEnd: () => { player.element.hidden = true; },
      });
      showPlayer(button);
    });
  }

  // MARK: How much a voice needs

  const amount = $("#amount");
  if (amount) {
    const drop = orb($(".meter canvas"), { form: 0 });
    const arc = $(".meter .filled"), advice = $("#advice"), seconds = $("#seconds");
    const show = () => {
      const value = Number(amount.value), part = Math.min(1, value / 12);
      drop.target = part;
      drop.draw();
      arc.style.strokeDashoffset = 100 - 100 * part;
      arc.style.opacity = value ? 1 : 0;
      seconds.textContent = `${value} s of clean speech`;
      const words = value === 0 ? "Nothing recorded yet" : value >= 12 ? "Great, that is enough"
        : value >= 5 ? "Good, more is better" : "A little more is needed";
      if (advice.textContent !== words) { advice.textContent = words; drop.poke(); }
      amount.setAttribute("aria-valuetext", `${value} seconds: ${words}`);
      amount.style.setProperty("--part", `${(value / Number(amount.max)) * 100}%`);
    };
    amount.addEventListener("input", show);
    show();
  }

  // MARK: The rest

  /** A link to an answer opens it. */
  const unfold = () => {
    const answer = document.getElementById(location.hash.slice(1));
    if (answer?.matches("details")) answer.open = true;
  };
  addEventListener("hashchange", unfold);
  unfold();

  for (const button of $$(".fork")) {
    const strike = fork($("canvas", button), Number(button.dataset.size));
    button.addEventListener("click", strike);
    new IntersectionObserver(([entry], watch) => {
      if (!entry.isIntersecting) return;
      watch.disconnect();
      setTimeout(strike, 300);
    }, { threshold: 0.6 }).observe(button);
  }

  for (const block of $$(".code")) {
    const copy = make("button", { type: "button", class: "pill small" }, "Copy");
    copy.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText($("code", block).textContent.trim());
        copy.textContent = "Copied";
      } catch {
        getSelection().selectAllChildren($("code", block));
        copy.textContent = "Press ⌘C";
      }
      setTimeout(() => { copy.textContent = "Copy"; }, 1800);
    });
    block.append(copy);
  }

  const find = $("#find");
  if (find) {
    find.parentElement.hidden = false;
    const problems = $$(".problem"), none = $("#none");
    find.addEventListener("input", () => {
      const asked = find.value.toLowerCase().split(/\s+/).filter(Boolean);
      for (const problem of problems) {
        const text = problem.textContent.toLowerCase();
        problem.hidden = !asked.every((word) => text.includes(word));
      }
      for (const group of $$(".problems")) group.hidden = !$(".problem:not([hidden])", group);
      none.hidden = problems.some((problem) => !problem.hidden);
    });
  }
})();
