function title(description) {
    const match = /^(?:[^\s]*\/)?pacman\s+(-[RS][A-Za-z]*|--remove|--sync)\s*(.*)$/.exec(description || "");
    if (!match)
        return description || "(tanpa deskripsi)";

    const flags = match[1];
    const removing = flags === "--remove" || flags.startsWith("-R");
    const upgrading = /S.*u/.test(flags) || /(?:^|\s)--sysupgrade(?:\s|$)/.test(match[2]);
    const options = /^(?:--noconfirm|--needed|--noprogressbar|--quiet|--verbose|--refresh|--sysupgrade|-[yu]+)$/;
    const packages = match[2].trim().split(/\s+/).filter(word => word && !options.test(word));
    if (packages.some(word => !/^[a-zA-Z0-9@._+-]+(?:\/[a-zA-Z0-9@._+-]+)?$/.test(word) || word.startsWith("-")))
        return description;
    if (!packages.length)
        return upgrading ? "Perbarui sistem" : description;

    return (removing ? "Copot " : upgrading ? "Perbarui " : "Pasang ") + packages.slice(0, 3).join(", ") +
           (packages.length > 3 ? " +" + (packages.length - 3) + " paket" : "");
}

function groups(snapshots) {
    const byNumber = new Map(snapshots.map(s => [Number(s.number), s]));
    const paired = new Set();
    const rows = [];
    for (const post of snapshots) {
        const pre = byNumber.get(Number(post.preNumber));
        if (post.type !== "post" || !pre || pre.type !== "pre" || paired.has(pre))
            continue;
        paired.add(pre);
        paired.add(post);
        rows.push([pre, post]);
    }
    for (const snap of snapshots)
        if (!paired.has(snap))
            rows.push([snap]);
    return rows.sort((a, b) => b[b.length - 1].number - a[a.length - 1].number);
}

function relativeDate(value, now) {
    const date = new Date(String(value || "").replace(" ", "T"));
    if (isNaN(date.getTime()))
        return value || "Tanggal tidak tersedia";
    const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
    const day = date.toDateString();
    const prefix = day === now.toDateString() ? "Hari ini" : day === yesterday.toDateString() ? "Kemarin" : "";
    return prefix ? prefix + " " + String(date.getHours()).padStart(2, "0") + ":" +
                    String(date.getMinutes()).padStart(2, "0") : value;
}
