/*
  Scroll-driven app screens (Meng To's scroll-scrubbed-visual-sequence skill):
  scroll position is the only source of truth, and the picture is drawn straight from it each frame,
  with no easing and no timed transitions, so it moves exactly as far as the page does and stops when it stops.

  .tour  a sticky phone (the coach tour, payment links, booking from chat). Each screen gets a share of the scroll sized to what it has to show:
         a short pause on its top, then the screen scrolls inside the phone (one pixel per pixel),
         then the next screen slides up over it. A screen no taller than the phone takes only the pause
         and the slide, so the phone is never still for long.
  .reel  a row of phones carried sideways while each screen scrolls; the section is only as tall as
         that movement needs.

  The sections' heights (--h, --hm) and the step anchors are set here from the measured screens.
  Plain content instead (html.screens-static, see screens.css) when motion is reduced, or when the
  page cannot scroll itself (an embed that is as tall as the page, where nothing could stay pinned).
*/
(() => {
  const root = document.documentElement;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  root.classList.add('screens-js');

  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const isStatic = () => reduce.matches || innerHeight > 2400;

  // how far a screen image must move to show its foot inside the phone
  const travel = (img) => Math.max(0, img.offsetHeight - img.parentElement.clientHeight);
  const move = (el, y, x = 0) => { el.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`; };

  // the pinned distance: how far the page scrolls while the stage stays put, and how far it has gone
  const pinned = (section, stage) => {
    const distance = Math.max(1, section.offsetHeight - stage.offsetHeight);
    return { distance, at: clamp(-section.getBoundingClientRect().top, 0, distance) };
  };

  // a section's height in screens (the stage is one screen) for the kit's --h and --hm
  const setScreens = (section, stage, length) => {
    const h = ((stage.offsetHeight + length) / stage.offsetHeight).toFixed(3);
    section.style.setProperty('--h', h);
    section.style.setProperty('--hm', h);
  };

  function tour(section) {
    const stage = section.querySelector('.tour__stage');
    const steps = [...section.querySelectorAll('.tour__steps li')];
    const marks = [...section.querySelectorAll('.tour__mark')];
    const shots = [...section.querySelectorAll('.tour__screen > :is(img, .drawn)')];
    const count = section.querySelector('.tour__count');
    const n = shots.length;
    let plan = null;
    let last = -1;

    const measure = () => {
      const vh = stage.offsetHeight;
      const phone = shots[0].parentElement.clientHeight;
      const hold = vh * 0.1, slide = vh * 0.45, tail = vh * 0.1;
      let at = 0;
      const parts = shots.map((img, k) => {
        const t = travel(img);
        const p = { start: at, hold, travel: t, slide: k < n - 1 ? slide : 0 };
        at += hold + t + (k < n - 1 ? slide : tail);
        return p;
      });
      setScreens(section, stage, at);
      const { distance } = pinned(section, stage);
      const scale = distance / at;   // the kit may round the height up (a phone's lvh): stretch the plan to fit
      parts.forEach((p, k) => { if (marks[k]) marks[k].style.top = `${((p.start + hold * 0.5) * scale).toFixed(0)}px`; });
      plan = { parts, total: at, phone, scale };
    };

    const draw = () => {
      if (!plan) measure();
      const { parts, phone, scale } = plan;
      const s = pinned(section, stage).at / scale;
      section.style.setProperty('--p', (s / plan.total).toFixed(4));
      // the screen whose share we are in, and how far through its slide the next one is
      let k = parts.findIndex((p, i) => i === n - 1 || s < parts[i + 1].start);
      const p = parts[k];
      const inside = clamp(s - p.start - p.hold, 0, p.travel);
      const t = p.slide ? clamp((s - p.start - p.hold - p.travel) / p.slide) : 0;
      shots.forEach((img, i) => {
        if (i === k) { move(img, -inside - phone * 0.2 * t); img.style.visibility = 'visible'; }
        else if (i === k + 1 && t > 0) { move(img, phone * (1 - t)); img.style.visibility = 'visible'; }
        else { move(img, i < k ? -parts[i].travel : phone); img.style.visibility = 'hidden'; }
      });
      const active = t >= 0.5 ? k + 1 : k;
      if (active !== last) {
        steps.forEach((li, i) => {
          li.classList.toggle('is-active', i === active);
          li.querySelector('a')?.setAttribute('aria-current', i === active ? 'step' : 'false');
        });
        count?.replaceChildren(`${String(active + 1).padStart(2, '0')} / ${String(n).padStart(2, '0')}`);
        last = active;
      }
    };

    // a step link scrolls to the top of that step's share
    steps.forEach((li, i) => li.querySelector('a')?.addEventListener('click', (e) => {
      if (isStatic() || !plan) return;
      e.preventDefault();
      const by = section.getBoundingClientRect().top + (plan.parts[i].start + plan.parts[i].hold * 0.5) * plan.scale;
      const scroller = document.scrollingElement;
      (scroller.scrollHeight > scroller.clientHeight + 1 ? window : document.body).scrollBy({ top: by, behavior: 'smooth' });
    }));

    return { draw, measure: () => { plan = null; measure(); } };
  }

  function reel(section) {
    const stage = section.querySelector('.reel__stage');
    const row = section.querySelector('.reel__row');
    const imgs = [...row.querySelectorAll('.device__screen img')];
    const items = [...row.querySelectorAll('.reel__item')];
    let plan = null;

    const measure = () => {
      const vh = stage.offsetHeight;
      // carry the row until the last phone sits as far from the right edge as the heading is from the left
      // (measured from the phones themselves: the row's scrollWidth leaves out any right-hand margin)
      const gutter = parseFloat(getComputedStyle(row).paddingLeft) || 0;
      const end = items.at(-1).getBoundingClientRect().right - row.getBoundingClientRect().left;
      const span = Math.max(0, end + gutter - row.clientWidth);
      const travels = imgs.map(travel);
      // long enough for the row to cross and for every screen to scroll to its foot, plus a short rest
      const length = Math.max(span, ...travels) + vh * 0.15;
      setScreens(section, stage, length);
      plan = { span, travels };
    };

    const draw = () => {
      if (!plan) measure();
      const { distance, at } = pinned(section, stage);
      const p = at / distance;
      move(row, 0, -plan.span * p);
      imgs.forEach((img, i) => move(img, -plan.travels[i] * clamp(p * 1.15)));
    };

    return { draw, measure: () => { plan = null; measure(); } };
  }

  const parts = [...document.querySelectorAll('.tour')].map(tour).concat([...document.querySelectorAll('.reel')].map(reel));

  let still = null;
  let queued = false;
  let remeasure = true;
  const frame = () => {
    queued = false;
    const now = isStatic();
    if (now !== still) {
      still = now;
      root.classList.toggle('screens-static', still);
      remeasure = true;
    }
    if (still) {
      // plain content: the first screen of the tour shows, nothing moves
      document.querySelectorAll('.tour__screen > *, .reel__row, .device__screen img').forEach((el) => { el.style.transform = ''; el.style.visibility = ''; });
      return;
    }
    if (remeasure) { parts.forEach((p) => p.measure()); remeasure = false; }
    parts.forEach((p) => p.draw());
  };
  const request = () => { if (!queued) { queued = true; requestAnimationFrame(frame); } };
  const resized = () => { remeasure = true; request(); };

  // capture catches scrolling on the window and on any element that scrolls the page (an embed's body)
  document.addEventListener('scroll', request, { passive: true, capture: true });
  addEventListener('resize', resized);
  reduce.addEventListener?.('change', resized);
  document.querySelectorAll('.device__screen img').forEach((img) => img.complete || img.addEventListener('load', resized, { once: true }));
  document.fonts?.ready.then(resized);

  request();
})();
