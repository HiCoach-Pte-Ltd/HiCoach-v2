/*
  The hero's business cards (docs/brand.md, "The website"): a lesson request, booked, paid,
  and this month's total counting up. Wide screens stack all four beside the phones; narrower
  ones show them one after another in one place, ending on the month. It plays once (under
  5 seconds, so it needs no pause button). With reduced motion, or without this script, the
  final state shows at once.
*/
(function () {
  var biz = document.querySelector('.biz');
  if (!biz) return;
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  var cards = Array.prototype.slice.call(biz.querySelectorAll('.biz__card'));
  var total = biz.querySelector('[data-count-to]');
  var stacked = window.matchMedia('(min-width: 1280px)').matches;
  var money = new Intl.NumberFormat('en-SG', { maximumFractionDigits: 0 });

  function countUp(el) {
    var to = Number(el.getAttribute('data-count-to'));
    var start = null;
    function frame(t) {
      if (start === null) start = t;
      var p = Math.min((t - start) / 1100, 1);
      var eased = 1 - Math.pow(1 - p, 3);
      el.textContent = 'S$' + money.format(Math.round(to * eased));
      if (p < 1) requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }

  biz.classList.add('is-playing');
  cards.forEach(function (card, i) {
    setTimeout(function () {
      if (!stacked && i > 0) cards[i - 1].classList.remove('is-on');
      card.classList.add('is-on');
      if (total && card.contains(total)) countUp(total);
    }, 900 + i * 950);
  });
})();
