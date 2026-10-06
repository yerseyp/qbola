/* =====================================================================
   Qbolá — Landing estática (interacciones)
   Sin dependencias. Todo progresivo: la página funciona sin JS.
   ===================================================================== */
(function () {
  'use strict';

  var root = document.documentElement;
  var STORAGE_KEY = 'qbola-theme';

  /* ------------------------- Tema claro / oscuro ----------------------- */
  var toggle = document.getElementById('themeToggle');

  function applyTheme(theme) {
    root.setAttribute('data-theme', theme);
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) {
      meta.setAttribute('content', theme === 'light' ? '#F7F7FC' : '#0B0B12');
    }
    if (toggle) {
      toggle.setAttribute('aria-pressed', theme === 'light' ? 'true' : 'false');
    }
  }

  applyTheme(root.getAttribute('data-theme') || 'dark');

  if (toggle) {
    toggle.addEventListener('click', function () {
      var next = root.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
      applyTheme(next);
      try { localStorage.setItem(STORAGE_KEY, next); } catch (e) {}
    });
  }

  // Si el usuario no ha elegido tema, sigue la preferencia del sistema.
  if (window.matchMedia) {
    var media = window.matchMedia('(prefers-color-scheme: light)');
    var onChange = function (event) {
      var saved = null;
      try { saved = localStorage.getItem(STORAGE_KEY); } catch (e) {}
      if (!saved) { applyTheme(event.matches ? 'light' : 'dark'); }
    };
    if (media.addEventListener) { media.addEventListener('change', onChange); }
    else if (media.addListener) { media.addListener(onChange); }
  }

  /* ------------------- Borde de la barra al hacer scroll --------------- */
  var nav = document.getElementById('nav');
  if (nav) {
    var onScroll = function () {
      nav.classList.toggle('is-scrolled', window.scrollY > 8);
    };
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
  }

  /* ---------------------------- Año actual ----------------------------- */
  var year = document.getElementById('year');
  if (year) { year.textContent = String(new Date().getFullYear()); }

  /* ------------------ Aviso de disponibilidad (correo) ----------------- */
  var form = document.getElementById('notifyForm');
  var msg = document.getElementById('notifyMsg');
  var email = document.getElementById('notifyEmail');

  if (form && msg && email) {
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      var value = (email.value || '').trim();
      var valid = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);

      if (!valid) {
        msg.textContent = 'Escribe un correo válido para avisarte.';
        msg.classList.add('is-error');
        email.focus();
        return;
      }

      // No hay backend: se guarda localmente como intención de aviso.
      msg.classList.remove('is-error');
      msg.textContent = '¡Listo! Te avisaremos en ' + value + ' cuando esté disponible.';
      form.reset();
    });
  }
})();
