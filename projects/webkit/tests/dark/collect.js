// What tools/dark_measure.py measures of a page (webcore-dump --evaluate runs
// it in the page): the view's text runs (one a line box of a text node),
// pictures, boxes with a ground of their own and what the page demands
// (data-dark), in view coordinates, a JSON object a line.
(() => {
    if (typeof lookAgain === 'function') lookAgain();
    const out = [];
    const width = innerWidth, height = innerHeight;
    const seen = r => r.width > 1 && r.height > 1 && r.right > 0 && r.bottom > 0 && r.left < width && r.top < height;
    const round = v => Math.round(v * 100) / 100;
    const place = r => ({ x: round(r.left), y: round(r.top), w: round(r.width), h: round(r.height) });
    const hidden = node => {
        for (let e = node; e; e = e.parentElement || (e.getRootNode && e.getRootNode().host))
            if (getComputedStyle(e).opacity < 0.1) return true;
        return false;
    };
    // Not painted at all (a folded table's rows, content-visibility), or
    // under something opaque at its middle (a dialog, an open menu): what
    // is there in the picture is not this text.
    const opaque = e => {
        const style = getComputedStyle(e);
        if (style.opacity < 0.95) return false;
        if (e.localName === 'img' || e.localName === 'video') return true;
        const alpha = /rgba\(.*,\s*([\d.]+)\)/.exec(style.backgroundColor);
        return !alpha || +alpha[1] >= 0.95;
    };
    const covered = (element, r) => {
        const x = (Math.max(r.left, 0) + Math.min(r.right, width)) / 2, y = (Math.max(r.top, 0) + Math.min(r.bottom, height)) / 2;
        const root = element.getRootNode();
        const stack = (root.elementsFromPoint ? root : document).elementsFromPoint(x, y);
        const own = stack.findIndex(e => e === element || element.contains(e) || e.contains(element));
        return stack.slice(0, own < 0 ? 0 : own).some(opaque);
    };
    const visit = root => {
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
        for (let node = root.nodeType === 1 ? root : walker.nextNode(); node; node = walker.nextNode()) {
            if (node.nodeType === 3) {
                const text = node.data;
                const parent = node.parentElement || (node.parentNode && node.parentNode.host);
                if (!text.trim() || !parent) continue;
                const style = getComputedStyle(parent);
                if (style.visibility !== 'visible' || style.display === 'none' || (parent.checkVisibility && !parent.checkVisibility()) || hidden(parent)) continue;
                const range = document.createRange();
                range.selectNodeContents(node);
                for (const r of range.getClientRects()) {
                    if (!seen(r) || covered(parent, r)) continue;
                    out.push({ kind: 'text', ...place(r), size: parseFloat(style.fontSize), weight: +style.fontWeight || 400, color: style.webkitTextFillColor || style.color, text: text.trim().replace(/\s+/g, ' ').slice(0, 40) });
                }
                continue;
            }
            if (node.shadowRoot) visit(node.shadowRoot);
            const r = node.getBoundingClientRect();
            const style = getComputedStyle(node);
            if (style.visibility !== 'visible' || !seen(r) || (node.checkVisibility && !node.checkVisibility()) || hidden(node)) continue;
            const tag = node.localName;
            if (['img', 'canvas', 'video', 'svg', 'image', 'input'].includes(tag) && (tag !== 'input' || node.type === 'image'))
                out.push({ kind: 'image', what: tag, ...place(r) });
            else if (style.backgroundImage.includes('url('))
                out.push({ kind: 'image', what: 'background', ...place(r) });
            const expect = node.getAttribute('data-dark');
            if (expect) out.push({ kind: 'expect', ...place(r), what: expect, id: node.id, tag, text: (node.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 40) });
            if (style.backgroundColor !== 'rgba(0, 0, 0, 0)' && r.width >= 24 && r.height >= 16)
                out.push({ kind: 'box', ...place(r), color: style.backgroundColor });
        }
    };
    visit(document.documentElement);
    return out.map(x => JSON.stringify(x)).join('\n') + '\n';
})()
