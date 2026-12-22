function size(bytes) {
    if (typeof bytes !== "number" || !isFinite(bytes) || bytes < 0)
        return "tidak tersedia";
    if (bytes >= 1024 ** 3)
        return (bytes / 1024 ** 3).toFixed(2) + " GiB";
    if (bytes >= 1024 ** 2)
        return (bytes / 1024 ** 2).toFixed(1) + " MiB";
    if (bytes >= 1024)
        return Math.round(bytes / 1024) + " KiB";
    return bytes + " B";
}

function actionable(item) {
    if (typeof item.canClean === "boolean")
        return item.canClean;
    return item.count > 0 || item.reclaimableBytes > 0;
}
