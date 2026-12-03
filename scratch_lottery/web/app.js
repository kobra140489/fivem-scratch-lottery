/*
    Scratch Lottery UI.
    Display only: every number shown here was decided by the server.
    All text is inserted with textContent (never innerHTML) so names can't inject markup.

    Preview outside the game: open index.html?demo=scratch | shop | manage | admin
*/
(() => {
    'use strict';

    const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : null;
    const $ = (s) => document.querySelector(s);
    let TICKETS = {};
    let CUR = '$';
    let current = null;      // which view is open
    let shopData = null;

    const money = (n) => CUR + Number(n || 0).toLocaleString('en-US');

    function el(tag, cls, text) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (text !== undefined && text !== null) e.textContent = String(text);
        return e;
    }

    async function post(name, body) {
        if (!RES) return demoPost(name, body || {});
        try {
            const r = await fetch(`https://${RES}/${name}`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json; charset=UTF-8' },
                body: JSON.stringify(body || {}),
            });
            return await r.json();
        } catch (e) {
            return { ok: false };
        }
    }

    function show(id) {
        ['scratch', 'shop', 'admin'].forEach((v) => { $('#' + v).hidden = v !== id; });
        current = id;
    }

    function close() {
        show(null);
        post('close');
    }

    function applyTheme(node, t) {
        const th = (t && t.theme) || {};
        node.style.setProperty('--accent', th.accent || '#ffd24a');
        node.style.setProperty('--panel', th.panel || '#111');
    }

    /* ------------------------------------------------------------------ */
    /* SCRATCH                                                            */
    /* ------------------------------------------------------------------ */
    const coat = $('#coat');
    const ctx = coat.getContext('2d', { willReadFrequently: true });
    let revealed = false;
    let scratchData = null;
    let drawing = false;
    let last = null;
    let lastCheck = 0;

    function openScratch(d) {
        const t = TICKETS[d.item] || { label: d.item, theme: {}, game: d.layout.winning ? 'numbers' : 'match3' };
        scratchData = d;
        revealed = false;
        show('scratch');

        applyTheme($('#ticket'), t);
        $('#ticket-art').src = t.image || '';
        $('#serial').textContent = d.serial || '';
        $('#result').hidden = true;
        $('#result').classList.remove('win');
        $('#reveal-all').hidden = false;
        $('#scratch-hint').hidden = false;
        coat.classList.remove('gone');

        const inner = $('#play-inner');
        inner.replaceChildren();

        if (d.layout.winning) {
            inner.append(el('div', 'play-title', 'Winning numbers'));
            const row = el('div', 'winning-row');
            d.layout.winning.forEach((n) => row.append(el('div', 'ball', n)));
            inner.append(row, el('div', 'play-title', 'Your numbers'));
            const grid = el('div', 'grid2');
            d.layout.yours.forEach((y) => {
                const c = el('div', 'cell');
                c.dataset.win = d.prize > 0 && d.layout.winning.includes(y.n) ? '1' : '';
                c.append(el('span', 'num', y.n), el('small', '', money(y.amount)));
                grid.append(c);
            });
            inner.append(grid);
        } else {
            inner.append(el('div', 'play-title', 'Match 3 to win'));
            const grid = el('div', 'grid3');
            d.layout.cells.forEach((amount) => {
                const c = el('div', 'cell', money(amount));
                c.dataset.win = d.prize > 0 && amount === d.prize ? '1' : '';
                grid.append(c);
            });
            inner.append(grid);
        }

        requestAnimationFrame(() => paintCoat(t));
    }

    function paintCoat(t) {
        const rect = coat.getBoundingClientRect();
        const w = Math.max(50, Math.round(rect.width));
        const h = Math.max(50, Math.round(rect.height));
        coat.width = w;
        coat.height = h;
        const th = t.theme || {};
        const base = th.coat || '#b8b8b8';

        ctx.globalCompositeOperation = 'source-over';
        ctx.fillStyle = base;
        ctx.fillRect(0, 0, w, h);

        // brushed-metal sheen
        const g = ctx.createLinearGradient(0, 0, w, h);
        g.addColorStop(0, 'rgba(255,255,255,.35)');
        g.addColorStop(0.5, 'rgba(0,0,0,.12)');
        g.addColorStop(1, 'rgba(255,255,255,.25)');
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, w, h);

        // speckle
        for (let i = 0; i < (w * h) / 60; i++) {
            ctx.fillStyle = Math.random() > 0.5 ? 'rgba(255,255,255,.12)' : 'rgba(0,0,0,.10)';
            ctx.fillRect(Math.random() * w, Math.random() * h, 1.5, 1.5);
        }

        // repeated word
        const word = String(th.coatText || 'SCRATCH').slice(0, 12);
        ctx.save();
        ctx.translate(w / 2, h / 2);
        ctx.rotate(-0.35);
        ctx.font = `900 ${Math.round(h / 11)}px 'Arial Black', Impact, sans-serif`;
        ctx.textAlign = 'center';
        ctx.fillStyle = 'rgba(0,0,0,.16)';
        const stepY = h / 6;
        const stepX = ctx.measureText(word).width + w / 9;
        for (let y = -h; y <= h; y += stepY) {
            const shift = (Math.round(y / stepY) % 2) * (stepX / 2);
            for (let x = -w * 1.5; x <= w * 1.5; x += stepX) ctx.fillText(word, x + shift, y);
        }
        ctx.restore();

        ctx.font = `800 ${Math.round(h / 16)}px 'Segoe UI', Arial, sans-serif`;
        ctx.textAlign = 'center';
        ctx.fillStyle = 'rgba(0,0,0,.55)';
        ctx.fillText('SCRATCH HERE', w / 2, h / 2);
    }

    function pointerPos(e) {
        const r = coat.getBoundingClientRect();
        return { x: (e.clientX - r.left) * (coat.width / r.width), y: (e.clientY - r.top) * (coat.height / r.height) };
    }

    function scratchTo(p) {
        ctx.globalCompositeOperation = 'destination-out';
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.lineWidth = coat.width * 0.11;
        ctx.beginPath();
        ctx.moveTo(last.x, last.y);
        ctx.lineTo(p.x + 0.01, p.y + 0.01);
        ctx.stroke();
        last = p;

        const now = performance.now();
        if (now - lastCheck > 180) {
            lastCheck = now;
            if (clearedShare() > 0.6) reveal();
        }
    }

    function clearedShare() {
        const data = ctx.getImageData(0, 0, coat.width, coat.height).data;
        let clear = 0, total = 0;
        for (let i = 3; i < data.length; i += 4 * 24) {
            total++;
            if (data[i] < 40) clear++;
        }
        return total ? clear / total : 0;
    }

    coat.addEventListener('pointerdown', (e) => {
        if (revealed) return;
        drawing = true;
        coat.setPointerCapture(e.pointerId);
        last = pointerPos(e);
        scratchTo(last);
    });
    coat.addEventListener('pointermove', (e) => { if (drawing && !revealed) scratchTo(pointerPos(e)); });
    ['pointerup', 'pointercancel', 'pointerleave'].forEach((n) => coat.addEventListener(n, () => { drawing = false; }));

    function reveal() {
        if (revealed || !scratchData) return;
        revealed = true;
        drawing = false;
        coat.classList.add('gone');
        $('#reveal-all').hidden = true;
        $('#scratch-hint').hidden = true;

        const prize = Number(scratchData.prize) || 0;
        document.querySelectorAll('#play-inner .cell').forEach((c) => {
            if (c.dataset.win === '1') c.classList.add('win');
        });
        const box = $('#result');
        box.hidden = false;
        box.classList.toggle('win', prize > 0);
        $('#result-title').textContent = prize > 0 ? 'Winner!' : 'No win';
        $('#result-amount').textContent = prize > 0 ? money(prize) : 'Better luck next time';
        $('#result-amount').style.fontSize = prize > 0 ? '' : '1em';

        post('revealed');
    }

    $('#reveal-all').addEventListener('click', reveal);
    $('#scratch-close').addEventListener('click', close);

    /* ------------------------------------------------------------------ */
    /* DISPENSER                                                          */
    /* ------------------------------------------------------------------ */
    const qty = {};

    function openShop(data, tab) {
        shopData = data;
        show('shop');
        $('#shop-label').textContent = data.label;
        $('#shop-tabs').hidden = !data.canManage;
        $('#shop-notice').hidden = data.open !== false;
        renderBuy();
        if (data.canManage) renderManage();
        setTab(data.canManage && tab === 'manage' ? 'manage' : 'buy');
    }

    function setTab(tab) {
        document.querySelectorAll('#shop-tabs .tab').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
        $('#shop-buy').hidden = tab !== 'buy';
        $('#shop-manage').hidden = tab !== 'manage';
        $('#shop').dataset.tab = tab;
    }
    document.querySelectorAll('#shop-tabs .tab').forEach((b) => b.addEventListener('click', () => setTab(b.dataset.tab)));

    async function shopAction(name, body) {
        const res = await post(name, Object.assign({ id: shopData.id }, body));
        if (res && res.data) openShop(res.data, $('#shop').dataset.tab);
        return res;
    }

    function renderBuy() {
        const wrap = el('div', 'cards');
        shopData.items.forEach((it) => {
            const t = TICKETS[it.item];
            if (!t) return;
            const unlimited = it.stock < 0;
            const available = it.enabled && (unlimited || it.stock > 0);
            const max = Math.max(1, Math.min(shopData.maxPerPurchase || 5, unlimited ? 99 : it.stock));
            qty[it.item] = Math.min(qty[it.item] || 1, max);

            const card = el('div', 'card' + (available ? '' : ' off'));
            applyTheme(card, t);
            const img = el('img', 'thumb');
            img.src = t.image || '';
            img.alt = '';

            const main = el('div', 'card-main');
            main.append(el('h2', '', t.label), el('p', '', t.description || ''));
            const odds = t.winChance > 0 ? `About 1 in ${(100 / t.winChance).toFixed(1)} wins` : '';
            main.append(el('div', 'meta', `Top prize ${money(t.top)}${odds ? ' · ' + odds : ''}`));
            main.append(el('div', 'meta', unlimited ? 'In stock' : (it.stock > 0 ? `${it.stock} in stock` : 'Sold out')));

            const row = el('div', 'row');
            row.append(el('div', 'price', money(it.price)));

            const step = el('div', 'stepper');
            const minus = el('button', '', '−');
            const count = el('span', '', qty[it.item]);
            const plus = el('button', '', '+');
            const buy = el('button', 'btn small', 'Buy');
            const refresh = () => {
                count.textContent = qty[it.item];
                buy.textContent = `Buy ${money(it.price * qty[it.item])}`;
            };
            minus.addEventListener('click', () => { qty[it.item] = Math.max(1, qty[it.item] - 1); refresh(); });
            plus.addEventListener('click', () => { qty[it.item] = Math.min(max, qty[it.item] + 1); refresh(); });
            step.append(minus, count, plus);
            buy.disabled = !available || shopData.open === false;
            buy.addEventListener('click', async () => {
                buy.disabled = true;
                await shopAction('buy', { item: it.item, qty: qty[it.item] });
                buy.disabled = false;
            });
            refresh();
            row.append(step, buy);
            main.append(row);
            card.append(img, main);
            wrap.append(card);
        });
        $('#shop-buy').replaceChildren(wrap);
    }

    function numberInput(value, min, max) {
        const i = el('input');
        i.type = 'number';
        i.value = value;
        i.min = min;
        i.max = max;
        i.step = 1;
        return i;
    }

    function renderManage() {
        const body = $('#shop-manage');
        body.replaceChildren();

        const bal = el('div', 'balance');
        const left = el('div', 'grow');
        left.append(el('div', 'meta', 'Earnings waiting to be collected'), el('b', '', money(shopData.balance)));
        const amount = numberInput(shopData.balance, 1, shopData.balance);
        const take = el('button', 'btn small', 'Withdraw');
        take.disabled = !(shopData.balance > 0);
        take.addEventListener('click', () => shopAction('withdraw', { amount: Math.floor(Number(amount.value)) }));
        bal.append(left, amount, take);
        body.append(bal);

        const table = el('table');
        const head = el('tr');
        ['Ticket', 'Stock', 'Buy stock (wholesale)', 'Your selling price'].forEach((h) => head.append(el('th', '', h)));
        table.append(head);

        shopData.items.forEach((it) => {
            const t = TICKETS[it.item];
            if (!t) return;
            const tr = el('tr');

            const name = el('td');
            name.append(el('b', '', t.label));
            if (!it.enabled) name.append(el('small', '', 'Disabled by the server'));
            tr.append(name);

            tr.append(el('td', '', `${it.stock} / ${shopData.maxStock}`));

            const restock = el('td');
            const rWrap = el('div', 'inline');
            const rQty = numberInput(10, 1, shopData.maxRestock);
            const rBtn = el('button', 'btn small', '');
            const rLabel = () => { rBtn.textContent = `Buy for ${money(it.wholesale * Math.max(0, Math.floor(Number(rQty.value) || 0)))}`; };
            rQty.addEventListener('input', rLabel);
            rLabel();
            rBtn.disabled = !it.enabled;
            rBtn.addEventListener('click', () => shopAction('restock', { item: it.item, qty: Math.floor(Number(rQty.value)) }));
            rWrap.append(rQty, rBtn);
            restock.append(rWrap, el('small', '', `${money(it.wholesale)} each`));
            tr.append(restock);

            const price = el('td');
            const pWrap = el('div', 'inline');
            const pIn = numberInput(it.price, it.minPrice, it.maxPrice);
            const pBtn = el('button', 'btn small ghost', 'Set');
            pBtn.addEventListener('click', () => shopAction('setPrice', { item: it.item, price: Math.floor(Number(pIn.value)) }));
            pWrap.append(pIn, pBtn);
            const profit = it.price - it.wholesale;
            price.append(pWrap, el('small', '', `${money(it.minPrice)} – ${money(it.maxPrice)} · profit ${money(profit)} per ticket`));
            tr.append(price);

            table.append(tr);
        });
        body.append(table);
    }

    /* ------------------------------------------------------------------ */
    /* ADMIN                                                              */
    /* ------------------------------------------------------------------ */
    async function adminAction(name, body) {
        const res = await post(name, body);
        if (res && res.ok && res.list) renderAdmin(res);
        return res;
    }

    function ownerText(d) {
        if (d.owner_type === 'none') return 'Server-run (unlimited stock)';
        return d.owner_name || d.owner || d.owner_type;
    }

    function renderAdmin(res) {
        show('admin');
        const body = $('#admin-body');
        body.replaceChildren();
        const s = res.stats || {};

        const stats = el('div', 'stats');
        [['Tickets sold', Number(s.sold || 0).toLocaleString('en-US')],
            ['Scratched', Number(s.scratched || 0).toLocaleString('en-US')],
            ['Prizes paid', money(s.paid)]].forEach(([k, v]) => {
            const b = el('div', 'stat');
            b.append(el('span', '', k), el('b', '', v));
            stats.append(b);
        });
        const br = el('div', 'stat');
        br.append(el('span', '', 'Safety breaker'), el('b', '', res.breakerOpen ? 'OK' : 'TRIPPED'));
        if (!res.breakerOpen) {
            const reset = el('button', 'btn small danger', 'Reset breaker');
            reset.addEventListener('click', () => adminAction('adminResetBreaker'));
            br.append(reset);
        }
        stats.append(br);
        body.append(stats);

        body.append(el('h3', '', 'Place a new dispenser (you pick the spot and rotation next)'));
        const form = el('div', 'form');
        const label = el('input');
        label.type = 'text';
        label.maxLength = 60;
        label.placeholder = 'Name, e.g. Grove Street 24/7';
        const model = el('select');
        (res.models || []).forEach((m) => {
            const o = el('option', '', m.label);
            o.value = m.model;
            model.append(o);
        });
        const place = el('button', 'btn small', 'Choose spot');
        place.addEventListener('click', () => {
            if (!label.value.trim()) { label.focus(); return; }
            // the panel closes and a see-through preview follows where you look
            post('adminPlace', { label: label.value.trim(), model: model.value });
        });
        form.append(label, model, place);
        body.append(form);

        body.append(el('h3', '', `Dispensers (${res.list.length})`));
        const table = el('table');
        const head = el('tr');
        ['#', 'Name', 'Owner', 'Stock', 'Earnings', ''].forEach((h) => head.append(el('th', '', h)));
        table.append(head);

        res.list.forEach((d) => {
            const tr = el('tr');
            tr.append(el('td', '', d.id), el('td', '', d.label));

            const owner = el('td');
            owner.append(el('div', '', ownerText(d)));
            const edit = el('div', 'owner-edit');
            const type = el('select');
            [['none', 'Server-run'], ['player', 'Player'], ['job', 'Job']].forEach(([v, l]) => {
                const o = el('option', '', l);
                o.value = v;
                type.append(o);
            });
            type.value = d.owner_type;
            const target = el('input');
            target.type = 'text';
            const grade = numberInput(d.owner_grade || 0, 0, 100);
            grade.title = 'Minimum job grade';
            const sync = () => {
                target.hidden = type.value === 'none';
                grade.hidden = type.value !== 'job';
                target.placeholder = type.value === 'player' ? 'Online player ID' : 'Job name';
            };
            type.addEventListener('change', sync);
            sync();
            const save = el('button', 'btn small ghost', 'Set owner');
            save.addEventListener('click', () => adminAction('adminSetOwner', {
                id: d.id, ownerType: type.value, target: target.value.trim(), grade: Math.floor(Number(grade.value) || 0),
            }));
            edit.append(type, target, grade, save);
            owner.append(edit);
            tr.append(owner);

            tr.append(el('td', '', d.owner_type === 'none' ? '∞' : Number(d.stock || 0)));
            tr.append(el('td', '', money(d.balance)));

            const act = el('td');
            const wrap = el('div', 'inline');
            const gps = el('button', 'btn small ghost', 'GPS');
            gps.addEventListener('click', () => post('adminWaypoint', { x: d.x, y: d.y }));
            const del = el('button', 'btn small danger', 'Delete');
            del.addEventListener('click', () => {
                if (del.dataset.armed) {
                    adminAction('adminDelete', { id: d.id });
                } else {
                    del.dataset.armed = '1';
                    del.textContent = 'Sure? Stock + earnings are lost';
                    setTimeout(() => { delete del.dataset.armed; del.textContent = 'Delete'; }, 4000);
                }
            });
            wrap.append(gps, del);
            act.append(wrap);
            tr.append(act);
            table.append(tr);
        });
        body.append(table);
    }

    /* ------------------------------------------------------------------ */
    /* WIRING                                                             */
    /* ------------------------------------------------------------------ */
    document.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', close));
    window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && current) close(); });

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.currency) CUR = String(m.currency);
        if (Array.isArray(m.tickets)) {
            TICKETS = {};
            m.tickets.forEach((t) => { TICKETS[t.item] = t; });
        }
        if (m.action === 'scratch') openScratch(m.data);
        else if (m.action === 'shop') openShop(m.data);
        else if (m.action === 'admin') renderAdmin(m.data);
        else if (m.action === 'close') show(null);
    });

    /* ------------------------------------------------------------------ */
    /* DEMO (browser preview only - never runs in game)                   */
    /* ------------------------------------------------------------------ */
    function demoTickets() {
        const mk = (item, label, game, image, accent, coat, coatText, panel, price, top) => ({
            item, label, game, image, top, winChance: 34.2, description: `Demo ticket. Top prize ${money(top)}.`,
            theme: { accent, coat, coatText, panel }, price,
        });
        return [
            mk('scratch_clover', 'Lucky Clover', 'match3', 'img/tickets/clover.svg', '#7CFC6A', '#b9c2b4', 'LUCKY', '#0d3b1e', 50, 2500),
            mk('scratch_cherry', 'Cherry Bomb', 'match3', 'img/tickets/cherry.svg', '#ff4d6d', '#c9b8bd', 'BOOM', '#3d0714', 100, 10000),
            mk('scratch_gold', 'Gold Rush', 'numbers', 'img/tickets/gold.svg', '#ffd24a', '#c9b06a', 'GOLD', '#3a2a05', 250, 50000),
            mk('scratch_diamond', 'Diamond Dynasty', 'match3', 'img/tickets/diamond.svg', '#7fe7ff', '#b4c4cf', 'ICE', '#071d3d', 500, 150000),
            mk('scratch_nights', 'Los Santos Nights', 'numbers', 'img/tickets/nights.svg', '#ff5fd2', '#b7a9c9', 'NIGHTS', '#1a0b3a', 1000, 400000),
            mk('scratch_millionaire', 'Vinewood Millionaire', 'match3', 'img/tickets/millionaire.svg', '#ffe08a', '#d4c08a', 'VIP', '#141414', 2500, 1000000),
        ];
    }

    function demoShop(manage) {
        return {
            id: 1, label: 'Grove Street 24/7', owned: true, canManage: manage, open: true, balance: 18450,
            maxPerPurchase: 5, maxStock: 500, maxRestock: 100,
            items: demoTickets().map((t, i) => ({
                item: t.item, enabled: true, price: t.price, stock: [42, 17, 0, 8, 25, 3][i],
                wholesale: t.price * 0.8, minPrice: t.price * 0.8, maxPrice: t.price * 2.4,
            })),
        };
    }

    function demoAdmin() {
        return {
            ok: true, breakerOpen: true, stats: { sold: 12840, scratched: 12112, paid: 1893250 },
            models: [{ label: 'Cigarette-style machine', model: 'a' }, { label: 'No prop', model: '' }],
            list: [
                { id: 1, label: 'Grove Street 24/7', owner_type: 'player', owner_name: 'Jamal Carter', stock: 95, balance: 18450, x: 0, y: 0 },
                { id: 2, label: 'Vinewood Liquor', owner_type: 'job', owner_name: 'job: liquor (grade 2+)', owner_grade: 2, stock: 310, balance: 4200, x: 0, y: 0 },
                { id: 3, label: 'Legion Square kiosk', owner_type: 'none', stock: 0, balance: 0, x: 0, y: 0 },
            ],
        };
    }

    function demoPost(name) {
        if (name === 'buy' || name === 'restock' || name === 'setPrice' || name === 'withdraw') {
            return Promise.resolve({ ok: true, data: demoShop(true) });
        }
        if (name.startsWith('admin')) return Promise.resolve(demoAdmin());
        return Promise.resolve({ ok: true });
    }

    if (!RES) {
        document.body.classList.add('demo');
        const q = new URLSearchParams(location.search);
        const demo = q.get('demo') || 'scratch';
        const tickets = demoTickets();
        const send = (action, data) => window.postMessage({ action, data, tickets, currency: '$' }, '*');
        if (demo === 'shop') send('shop', demoShop(false));
        else if (demo === 'manage') { send('shop', demoShop(true)); setTimeout(() => setTab('manage'), 50); }
        else if (demo === 'admin') send('admin', demoAdmin());
        else {
            const t = tickets.find((x) => x.item === q.get('ticket')) || tickets[0];
            const win = q.get('win') !== '0';
            const layout = t.game === 'numbers'
                ? { winning: [7, 23], yours: [{ n: 11, amount: 500 }, { n: 23, amount: 2500 }, { n: 4, amount: 100 }, { n: 31, amount: 250 }, { n: 18, amount: 1000 }, { n: 36, amount: 5000 }] }
                : { cells: win ? [50, 250, 100, 250, 25, 1000, 250, 50, 100] : [50, 250, 100, 500, 25, 1000, 250, 50, 100] };
            if (t.game === 'numbers' && !win) layout.yours[1].n = 24;
            const prize = win ? (t.game === 'numbers' ? 2500 : 250) : 0;
            send('scratch', { item: t.item, serial: 'K7QF-2MPL-9XTR-HH3A', prize, layout });
        }
    }
})();
