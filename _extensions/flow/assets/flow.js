/* flow — interactivity for diagrams in HTML output (PDF output is unaffected).
 *
 *   hover / focus a node   → highlight it and its direct neighbours, show its tooltip
 *   click / Enter on node  → trace its whole upstream and downstream path (again to clear)
 *   Esc or click empty     → clear
 *   toolbar                → zoom in / out, reset, full screen, download SVG
 *   Ctrl/⌘ + wheel         → zoom at the pointer; drag to pan while zoomed in
 */
(function () {
  "use strict";

  var tooltip = null;
  function tipBox() {
    if (!tooltip) {
      tooltip = document.createElement("div");
      tooltip.className = "flow-tooltip";
      tooltip.setAttribute("role", "tooltip");
      document.body.appendChild(tooltip);
    }
    return tooltip;
  }
  function placeTip(x, y) {
    if (!tooltip) return;
    var pad = 14, r = tooltip.getBoundingClientRect();
    var left = x + pad, top = y + pad;
    if (left + r.width > window.innerWidth - 8) left = x - r.width - pad;
    if (top + r.height > window.innerHeight - 8) top = y - r.height - pad;
    tooltip.style.left = Math.max(8, left) + "px";
    tooltip.style.top = Math.max(8, top) + "px";
  }
  function showTip(root, el, x, y) {
    var key = el.getAttribute("data-tip");
    if (!key) return;
    var src = root.querySelector('.flow-tips [data-tip="' + key + '"]');
    if (!src) return;
    var t = tipBox();
    t.innerHTML = src.innerHTML;
    t.classList.add("flow-show");
    placeTip(x, y);
  }
  function hideTip() { if (tooltip) tooltip.classList.remove("flow-show"); }

  function setup(root) {
    var svg = root.querySelector("svg.flow-svg");
    if (!svg) return;
    var nodes = [].slice.call(svg.querySelectorAll(".flow-node"));
    var edges = [].slice.call(svg.querySelectorAll(".flow-edge"));
    var byId = {}, down = {}, up = {};
    nodes.forEach(function (n) { byId[n.getAttribute("data-id")] = n; });
    edges.forEach(function (e) {
      if (e.classList.contains("flow-edge-label")) return;
      var f = e.getAttribute("data-from"), t = e.getAttribute("data-to");
      (down[f] = down[f] || []).push(t);
      (up[t] = up[t] || []).push(f);
    });

    // ── highlighting ─────────────────────────────────────────────────────
    var traced = null;
    function clearAll() {
      traced = null;
      svg.classList.remove("flow-focus", "flow-trace");
      [].forEach.call(svg.querySelectorAll(".flow-on, .flow-origin"), function (x) {
        x.classList.remove("flow-on", "flow-origin");
      });
    }
    function mark(set, edgeOk) {
      nodes.forEach(function (n) { if (set[n.getAttribute("data-id")]) n.classList.add("flow-on"); });
      edges.forEach(function (e) {
        if (edgeOk(e.getAttribute("data-from"), e.getAttribute("data-to"))) e.classList.add("flow-on");
      });
    }
    function neighbours(id) {
      var set = {};
      set[id] = true;
      (down[id] || []).forEach(function (x) { set[x] = true; });
      (up[id] || []).forEach(function (x) { set[x] = true; });
      svg.classList.add("flow-focus");
      mark(set, function (f, t) { return f === id || t === id; });
    }
    function reach(start, adj) {
      var seen = {}, stack = [start];
      seen[start] = true;
      while (stack.length) {
        (adj[stack.pop()] || []).forEach(function (x) {
          if (!seen[x]) { seen[x] = true; stack.push(x); }
        });
      }
      return seen;
    }
    function trace(id) {
      clearAll();
      traced = id;
      var a = reach(id, up), b = reach(id, down), set = {};
      Object.keys(a).forEach(function (k) { set[k] = true; });
      Object.keys(b).forEach(function (k) { set[k] = true; });
      svg.classList.add("flow-trace");
      mark(set, function (f, t) { return (a[f] && a[t]) || (b[f] && b[t]); });
      if (byId[id]) byId[id].classList.add("flow-origin");
    }

    var moved = false; // set while panning, so a drag doesn't count as a click

    nodes.forEach(function (n) {
      var id = n.getAttribute("data-id");
      n.addEventListener("mouseenter", function (ev) {
        if (traced === null) neighbours(id);
        showTip(root, n, ev.clientX, ev.clientY);
      });
      n.addEventListener("mousemove", function (ev) { placeTip(ev.clientX, ev.clientY); });
      n.addEventListener("mouseleave", function () {
        if (traced === null) clearAll();
        hideTip();
      });
      n.addEventListener("focus", function () {
        if (traced === null) neighbours(id);
        var r = n.getBoundingClientRect();
        showTip(root, n, r.right, r.bottom);
      });
      n.addEventListener("blur", function () {
        if (traced === null) clearAll();
        hideTip();
      });
      if (n.closest("a")) return; // nodes with a link= navigate instead
      function toggle() { if (traced === id) clearAll(); else trace(id); }
      n.addEventListener("click", function (ev) {
        ev.stopPropagation();
        if (!moved) toggle();
      });
      n.addEventListener("keydown", function (ev) {
        if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); toggle(); }
      });
    });

    edges.forEach(function (e) {
      if (!e.hasAttribute("data-tip")) return;
      e.addEventListener("mouseenter", function (ev) { showTip(root, e, ev.clientX, ev.clientY); });
      e.addEventListener("mousemove", function (ev) { placeTip(ev.clientX, ev.clientY); });
      e.addEventListener("mouseleave", hideTip);
    });

    svg.addEventListener("click", function () { if (!moved) clearAll(); });
    root.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape") { clearAll(); hideTip(); }
    });

    // ── zoom & pan (by changing the viewBox) ────────────────────────────────
    var b0 = svg.viewBox.baseVal;
    var base = { x: b0.x, y: b0.y, w: b0.width, h: b0.height };
    var view = { x: base.x, y: base.y, w: base.w, h: base.h };
    function zoomed() { return view.w < base.w - 0.01; }
    function clamp() {
      view.x = Math.min(Math.max(view.x, base.x), base.x + base.w - view.w);
      view.y = Math.min(Math.max(view.y, base.y), base.y + base.h - view.h);
    }
    function apply() {
      svg.setAttribute("viewBox", [view.x, view.y, view.w, view.h].join(" "));
      root.classList.toggle("flow-zoomed", zoomed());
    }
    function zoom(factor, cx, cy) {
      var nw = Math.min(base.w, Math.max(base.w / 8, view.w / factor));
      var k = nw / view.w;
      if (cx === undefined) { cx = view.x + view.w / 2; cy = view.y + view.h / 2; }
      view.x = cx - (cx - view.x) * k;
      view.y = cy - (cy - view.y) * k;
      view.w = nw;
      view.h = view.h * k;
      clamp();
      apply();
    }
    function reset() {
      view = { x: base.x, y: base.y, w: base.w, h: base.h };
      apply();
    }
    function toSvg(ev) {
      var r = svg.getBoundingClientRect();
      return { x: view.x + (ev.clientX - r.left) / r.width * view.w,
               y: view.y + (ev.clientY - r.top) / r.height * view.h };
    }
    svg.addEventListener("wheel", function (ev) {
      if (!(ev.ctrlKey || ev.metaKey)) return; // plain scrolling keeps scrolling the page
      ev.preventDefault();
      var p = toSvg(ev);
      zoom(ev.deltaY < 0 ? 1.2 : 1 / 1.2, p.x, p.y);
    }, { passive: false });

    var drag = null;
    svg.addEventListener("pointerdown", function (ev) {
      moved = false;
      if (!zoomed() || ev.button !== 0) return;
      drag = { x: ev.clientX, y: ev.clientY, id: ev.pointerId };
    });
    svg.addEventListener("pointermove", function (ev) {
      if (!drag) return;
      var dx = ev.clientX - drag.x, dy = ev.clientY - drag.y;
      if (!moved && Math.abs(dx) + Math.abs(dy) < 4) return;
      if (!moved) { moved = true; svg.setPointerCapture(drag.id); root.classList.add("flow-panning"); hideTip(); }
      var r = svg.getBoundingClientRect();
      view.x -= dx / r.width * view.w;
      view.y -= dy / r.height * view.h;
      drag.x = ev.clientX;
      drag.y = ev.clientY;
      clamp();
      apply();
    });
    function endDrag() {
      drag = null;
      root.classList.remove("flow-panning");
      setTimeout(function () { moved = false; }, 0);
    }
    svg.addEventListener("pointerup", endDrag);
    svg.addEventListener("pointercancel", endDrag);

    // ── toolbar ──────────────────────────────────────────────────────────
    function download() {
      var clone = svg.cloneNode(true);
      var cs = getComputedStyle(root);
      clone.setAttribute("viewBox", [base.x, base.y, base.w, base.h].join(" "));
      clone.removeAttribute("class");
      [].forEach.call(clone.querySelectorAll(".flow-hit"), function (h) { h.remove(); });
      [].forEach.call(clone.querySelectorAll("[class]"), function (el) {
        el.classList.remove("flow-on", "flow-origin");
      });
      // resolve theme colours (CSS variables) so the file stands on its own
      [].forEach.call(clone.querySelectorAll("[style]"), function (el) {
        el.setAttribute("style", el.getAttribute("style").replace(/var\((--flow-[\w-]+)\)/g, function (m, v) {
          return cs.getPropertyValue(v).trim() || m;
        }));
      });
      var ns = "http://www.w3.org/2000/svg";
      var style = document.createElementNS(ns, "style");
      style.textContent = ".flow-label{display:flex;align-items:center;width:100%;height:100%;" +
        "line-height:1.25;white-space:nowrap;font-family:" + cs.fontFamily + "}.flow-label p{margin:0}";
      var bg = document.createElementNS(ns, "rect");
      bg.setAttribute("x", base.x); bg.setAttribute("y", base.y);
      bg.setAttribute("width", base.w); bg.setAttribute("height", base.h);
      bg.setAttribute("fill", getComputedStyle(document.body).backgroundColor || "#fff");
      clone.insertBefore(bg, clone.firstChild);
      clone.insertBefore(style, clone.firstChild);
      var data = '<?xml version="1.0" encoding="UTF-8"?>\n' + new XMLSerializer().serializeToString(clone);
      var a = document.createElement("a");
      a.href = URL.createObjectURL(new Blob([data], { type: "image/svg+xml" }));
      a.download = (root.id || "diagram") + ".svg";
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
    }

    [].forEach.call(root.querySelectorAll(".flow-toolbar button"), function (btn) {
      btn.addEventListener("click", function (ev) {
        ev.stopPropagation();
        var act = btn.getAttribute("data-act");
        if (act === "zoom-in") zoom(1.25);
        else if (act === "zoom-out") zoom(1 / 1.25);
        else if (act === "reset") { reset(); clearAll(); }
        else if (act === "fullscreen") {
          if (document.fullscreenElement) document.exitFullscreen();
          else if (root.requestFullscreen) root.requestFullscreen();
        } else if (act === "download") download();
      });
    });
  }

  function init() {
    [].forEach.call(document.querySelectorAll(".flow-diagram.flow-interactive"), setup);
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
