// The product tour on the home page: one app window that moves between screens and zooms in
// on the part each caption is about. No dependencies.
(function tour() {
  const root = document.querySelector("[data-tour]");
  if (!root) return;

  const stage = root.querySelector(".tour-stage");
  const camera = root.querySelector(".tour-camera");
  const screens = [...root.querySelectorAll(".tour-camera picture")];
  const captions = [...root.querySelectorAll(".tour-captions p")];
  const tabs = [...root.querySelectorAll(".tour-tabs button")];
  const toggle = root.querySelector(".tour-toggle");
  const calm = window.matchMedia("(prefers-reduced-motion: reduce)");

  const IMAGE_RATIO = 1640 / 2480;
  const LOOK = 1300;   // The whole window, before zooming in.
  const READ = 5200;   // Zooming in, then time to read.
  const LEAVE = 900;   // Zooming back out before the next screen.

  // The part of each screen to zoom to, as fractions of the picture: left, top, width, height.
  // The second set is for narrow stages, where less fits and still has to be readable.
  const SHOTS = [
    { wide: [0.18, 0.02, 0.56, 0.56], narrow: [0.19, 0.15, 0.4, 0.4] },
    { wide: [0.18, 0.55, 0.45, 0.45], narrow: [0.19, 0.57, 0.4, 0.4] },
    { wide: [0.4, 0.165, 0.57, 0.57], narrow: [0.59, 0.15, 0.4, 0.4] },
    { wide: [0.18, 0.1, 0.8, 0.8], narrow: [0.19, 0.25, 0.42, 0.42] },
    { wide: [0.18, 0.137, 0.56, 0.56], narrow: [0.27, 0.16, 0.38, 0.38] },
    { wide: [0.18, 0.35, 0.665, 0.65], narrow: [0.19, 0.6, 0.42, 0.42] },
  ];

  let current = 0;
  let zoomed = false;
  let playing = !calm.matches;
  let onScreen = false;
  let timers = [];

  const clear = () => { timers.forEach(clearTimeout); timers = []; };
  const after = (ms, run) => timers.push(setTimeout(run, ms));

  // Moves the camera so the wanted part is centred and the picture always covers the stage.
  function aim() {
    const width = stage.clientWidth;
    const height = stage.clientHeight;
    const imageHeight = width * IMAGE_RATIO;
    const cover = Math.max(1, height / imageHeight);
    let scale = cover;
    let x = 0;
    let y = 0;
    if (zoomed) {
      const [left, top, w, h] = SHOTS[current][width < 620 ? "narrow" : "wide"];
      scale = Math.max(cover, Math.min(1 / w, height / (h * imageHeight)));
      x = width / 2 - (left + w / 2) * width * scale;
      y = height / 2 - (top + h / 2) * imageHeight * scale;
      x = Math.min(0, Math.max(width - width * scale, x));
      y = Math.min(0, Math.max(height - imageHeight * scale, y));
    }
    camera.style.transform = `translate(${x}px, ${y}px) scale(${scale})`;
  }

  function show(index) {
    current = index;
    screens.forEach((el, i) => el.classList.toggle("on", i === index));
    captions.forEach((el, i) => { el.hidden = i !== index; });
    tabs.forEach((el, i) => el.setAttribute("aria-pressed", String(i === index)));
    // On a phone the tabs scroll sideways. Keep the current one in view without moving the page.
    const row = tabs[index].parentElement;
    row.scrollTo({ left: tabs[index].offsetLeft - (row.clientWidth - tabs[index].offsetWidth) / 2,
                   behavior: calm.matches ? "auto" : "smooth" });
  }

  const zoom = (on) => { zoomed = on; aim(); };

  // Shows a screen, zooms in, and moves on if the tour is playing.
  async function run(index) {
    clear();
    root.classList.remove("ticking");
    zoom(false);
    show(index);
    const picture = screens[index].querySelector("img");
    try { await picture.decode(); } catch { /* It appears when it has loaded. */ }
    if (current !== index) return;
    clear();

    if (calm.matches && !playing) return;
    after(LOOK, () => zoom(true));
    if (!playing || !onScreen) return;
    void root.offsetWidth; // Restarts the mark's animation from empty.
    root.classList.add("ticking");
    after(LOOK + READ, () => zoom(false));
    after(LOOK + READ + LEAVE, () => run((index + 1) % screens.length));
  }

  function setPlaying(value) {
    playing = value;
    toggle.setAttribute("aria-label", value ? "Pause the tour" : "Play the tour");
    toggle.dataset.state = value ? "playing" : "paused";
  }

  tabs.forEach((tab, index) => tab.addEventListener("click", () => {
    setPlaying(false); // Someone who picks a screen wants to stay on it.
    run(index);
  }));

  toggle.addEventListener("click", () => {
    setPlaying(!playing);
    if (playing) { run(current); return; }
    clear();
    root.classList.remove("ticking");
  });

  // Plays only while it can be seen.
  const visible = () => {
    if (playing && onScreen && !document.hidden) run(current);
    else if (playing) { clear(); root.classList.remove("ticking"); }
  };
  new IntersectionObserver(([entry]) => {
    if (entry.isIntersecting === onScreen) return;
    onScreen = entry.isIntersecting;
    visible();
  }, { threshold: 0.35 }).observe(stage);
  document.addEventListener("visibilitychange", visible);
  new ResizeObserver(aim).observe(stage);

  root.style.setProperty("--tour-step", `${LOOK + READ + LEAVE}ms`);
  root.classList.add("ready");
  setPlaying(playing);
  show(0);
  aim();
})();
