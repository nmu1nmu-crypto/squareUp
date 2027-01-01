// squareUp365.com: the settle-up calculator, the app tour tabs and store order.
// The page works without this file; it only adds the interactive parts.
(function () {
  "use strict";

  // ---------- Store badges: the visitor's own platform first ----------
  var ua = navigator.userAgent || "";
  if (/Android/i.test(ua)) {
    document.querySelectorAll("[data-stores]").forEach(function (box) {
      var android = box.querySelector('[data-store="android"]');
      if (android) box.prepend(android);
    });
  }

  // ---------- Settle-up calculator ----------
  // The same maths as the app (packages/squared_core): money in whole pence,
  // an equal split with the leftover pence going to the first people listed,
  // then the largest debtor pays the largest creditor until everyone is square.
  var form = document.getElementById("calc");
  if (form) setUpCalculator(form);

  function setUpCalculator(form) {
    var list = document.getElementById("people");
    var currency = document.getElementById("currency");
    var addButton = document.getElementById("add-person");
    var totalEl = document.getElementById("total");
    var shareEl = document.getElementById("share");
    var transfersEl = document.getElementById("transfers");
    var squareEl = document.getElementById("square");
    var MAX_PEOPLE = 12;
    var template = list.querySelector(".person").cloneNode(true);

    function format(minor) {
      return new Intl.NumberFormat("en-GB", { style: "currency", currency: currency.value }).format(minor / 100);
    }

    // "£12.50", "12,50" and "12" all read as money; anything else is invalid.
    function parseMinor(text) {
      var t = String(text).replace(/[£€$\s]/g, "").replace(/,(\d{1,2})$/, ".$1").replace(/,/g, "");
      if (t === "") return 0;
      if (!/^\d{0,7}(\.\d{0,2})?$/.test(t)) return null;
      var parts = t.split(".");
      return Number(parts[0] || 0) * 100 + Number(((parts[1] || "") + "00").slice(0, 2));
    }

    function people() {
      return Array.prototype.map.call(list.querySelectorAll(".person"), function (row, i) {
        var nameInput = row.querySelector('[name="name"]');
        var paidInput = row.querySelector('[name="paid"]');
        var name = nameInput.value.trim() || "Person " + (i + 1);
        var minor = parseMinor(paidInput.value);
        paidInput.setAttribute("aria-invalid", minor === null ? "true" : "false");
        return { name: name, paid: minor === null ? 0 : minor, slot: (i % 6) + 1 };
      });
    }

    function settle(ps) {
      var total = ps.reduce(function (s, p) { return s + p.paid; }, 0);
      var n = ps.length;
      var base = Math.floor(total / n);
      var extra = total - base * n;
      var balances = ps.map(function (p, i) {
        return { p: p, amount: p.paid - (base + (i < extra ? 1 : 0)) };
      });
      var creditors = balances.filter(function (b) { return b.amount > 0; });
      var debtors = balances.filter(function (b) { return b.amount < 0; });
      var transfers = [];
      while (creditors.length && debtors.length) {
        creditors.sort(function (a, b) { return b.amount - a.amount; });
        debtors.sort(function (a, b) { return a.amount - b.amount; });
        var c = creditors[0];
        var d = debtors[0];
        var pay = Math.min(c.amount, -d.amount);
        transfers.push({ from: d.p, to: c.p, amount: pay });
        c.amount -= pay;
        d.amount += pay;
        if (c.amount === 0) creditors.shift();
        if (d.amount === 0) debtors.shift();
      }
      return { total: total, base: base, extra: extra, transfers: transfers };
    }

    function avatar(p) {
      var el = document.createElement("span");
      el.className = "avatar m" + p.slot;
      el.textContent = p.name.charAt(0).toUpperCase();
      return el;
    }

    function render() {
      var ps = people();
      var rows = list.querySelectorAll(".person");
      rows.forEach(function (row, i) {
        row.querySelector(".avatar").textContent = ps[i].name.charAt(0).toUpperCase();
        row.querySelector('[name="paid"]').setAttribute("aria-label", "Paid by " + ps[i].name);
        var remove = row.querySelector("[data-remove]");
        remove.setAttribute("aria-label", "Remove " + ps[i].name);
        remove.disabled = rows.length <= 2;
      });
      addButton.disabled = rows.length >= MAX_PEOPLE;

      var r = settle(ps);
      totalEl.innerHTML = "";
      totalEl.append("Total ");
      var strong = document.createElement("strong");
      strong.textContent = format(r.total);
      totalEl.append(strong);

      shareEl.textContent = r.total === 0
        ? "Add what people paid to see the split."
        : "Split equally, " + format(r.base) + (r.extra ? " or " + format(r.base + 1) : "") + " each.";

      transfersEl.innerHTML = "";
      r.transfers.forEach(function (t) {
        var li = document.createElement("li");
        li.className = "transfer";
        var pair = document.createElement("span");
        pair.className = "pair";
        pair.setAttribute("aria-hidden", "true");
        pair.append(avatar(t.from), avatar(t.to));
        var who = document.createElement("span");
        who.className = "who";
        who.textContent = t.from.name + " pays " + t.to.name;
        var amount = document.createElement("span");
        amount.className = "amount";
        amount.textContent = format(t.amount);
        li.append(pair, who, amount);
        transfersEl.append(li);
      });
      squareEl.hidden = !(r.total > 0 && r.transfers.length === 0);
    }

    form.addEventListener("input", render);
    form.addEventListener("change", render);
    form.addEventListener("submit", function (e) { e.preventDefault(); });

    list.addEventListener("click", function (e) {
      var button = e.target.closest("[data-remove]");
      if (!button || button.disabled) return;
      var row = button.closest(".person");
      var next = row.nextElementSibling || row.previousElementSibling;
      row.remove();
      render();
      if (next) next.querySelector('[name="name"]').focus();
    });

    addButton.addEventListener("click", function () {
      var count = list.querySelectorAll(".person").length;
      if (count >= MAX_PEOPLE) return;
      var row = template.cloneNode(true);
      var nameInput = row.querySelector('[name="name"]');
      nameInput.value = "";
      nameInput.placeholder = "Name";
      row.querySelector('[name="paid"]').value = "";
      row.querySelector('[name="paid"]').placeholder = "0.00";
      list.append(row);
      render();
      nameInput.focus();
    });

    // Tidy amounts to two decimals when leaving the field.
    list.addEventListener("focusout", function (e) {
      if (e.target.name !== "paid" || e.target.value.trim() === "") return;
      var minor = parseMinor(e.target.value);
      if (minor !== null) e.target.value = (minor / 100).toFixed(2);
    });

    render();
  }

  // ---------- App tour tabs ----------
  var tablist = document.querySelector('[role="tablist"]');
  if (tablist) {
    var tabs = Array.prototype.slice.call(tablist.querySelectorAll('[role="tab"]'));
    var shots = document.querySelectorAll(".tour-shot img");
    tablist.hidden = false;

    function select(tab, focus) {
      tabs.forEach(function (t) {
        var on = t === tab;
        t.setAttribute("aria-selected", on ? "true" : "false");
        t.tabIndex = on ? 0 : -1;
        var panel = document.getElementById(t.getAttribute("aria-controls"));
        panel.hidden = !on;
        if (on) {
          var key = panel.getAttribute("data-shot");
          shots.forEach(function (img) {
            var show = img.getAttribute("data-shot") === key;
            if (show && img.hidden) {
              img.classList.remove("is-entering");
              void img.offsetWidth;
              img.classList.add("is-entering");
            }
            img.hidden = !show;
          });
        }
      });
      if (focus) tab.focus({ preventScroll: true });
    }

    tabs.forEach(function (tab, i) {
      tab.addEventListener("click", function () { select(tab, false); });
      tab.addEventListener("keydown", function (e) {
        var to = null;
        if (e.key === "ArrowRight") to = tabs[(i + 1) % tabs.length];
        if (e.key === "ArrowLeft") to = tabs[(i - 1 + tabs.length) % tabs.length];
        if (e.key === "Home") to = tabs[0];
        if (e.key === "End") to = tabs[tabs.length - 1];
        if (to) { e.preventDefault(); select(to, true); }
      });
    });
    select(tabs[0], false);
  }
})();
