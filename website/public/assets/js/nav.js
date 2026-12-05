/*
  Header menus on a computer open on hover (assets/kit/system.css). A click on a link inside an open
  menu closes it, so the person sees the section or page they chose instead of the menu still
  covering it: the pointer is still over the menu and the link still has focus, which would keep it
  open. The menu opens again once the pointer leaves that item, or when the keyboard moves into it.
*/
(() => {
  document.querySelectorAll('.nav__item').forEach((item) => {
    const menu = item.querySelector('.nav__menu');
    if (!menu) return;
    menu.addEventListener('click', (e) => {
      if (!e.target.closest('a[href]')) return;
      item.classList.add('is-dismissed');
      if (item.contains(document.activeElement)) document.activeElement.blur();
    });
    item.addEventListener('mouseleave', () => item.classList.remove('is-dismissed'));
    item.addEventListener('keyup', (e) => { if (e.key === 'Tab') item.classList.remove('is-dismissed'); });
  });
})();
