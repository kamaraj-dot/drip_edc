
(function () {
  // Disable the browser's right-click context menu.
  document.addEventListener(
    'contextmenu',
    function (event) {
      event.preventDefault();
    },
    true
  );

  // Block common browser developer shortcuts.
  document.addEventListener(
    'keydown',
    function (event) {
      const key = event.key.toLowerCase();

      const isF12 = key === 'f12';

      const isCtrlShiftI =
        (event.ctrlKey || event.metaKey) &&
        event.shiftKey &&
        key === 'i';

      const isCtrlShiftJ =
        (event.ctrlKey || event.metaKey) &&
        event.shiftKey &&
        key === 'j';

      const isCtrlShiftC =
        (event.ctrlKey || event.metaKey) &&
        event.shiftKey &&
        key === 'c';

      const isCtrlU =
        (event.ctrlKey || event.metaKey) &&
        !event.shiftKey &&
        key === 'u';

      if (
        isF12 ||
        isCtrlShiftI ||
        isCtrlShiftJ ||
        isCtrlShiftC ||
        isCtrlU
      ) {
        event.preventDefault();
        event.stopPropagation();
        event.stopImmediatePropagation();
      }
    },
    true
  );
})();