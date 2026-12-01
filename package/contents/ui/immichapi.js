.pragma library

var requiredPermissions = ["asset.read", "asset.view", "asset.download", "album.read", "tag.read"]

var operationPermission = {
    albums: "album.read",
    tags: "tag.read",
    search: "asset.read",
    download: "asset.download"
}

function normalizeServerUrl(input) {
    var value = String(input || "").trim()
    if (!value.length) {
        return ""
    }
    if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(value)) {
        value = "https://" + value
    }
    while (value.endsWith("/")) {
        value = value.slice(0, -1)
    }
    return value
}

function apiBase(serverUrl) {
    var normalized = normalizeServerUrl(serverUrl)
    if (!normalized.length) {
        return ""
    }
    if (normalized.toLowerCase().endsWith("/api")) {
        return normalized
    }
    return normalized + "/api"
}

function apiKeysPageUrl(serverUrl) {
    var normalized = normalizeServerUrl(serverUrl)
    if (!/^https?:\/\//i.test(normalized)) {
        return ""
    }
    if (normalized.toLowerCase().endsWith("/api")) {
        normalized = normalized.slice(0, -4)
    }
    return normalized + "/user-settings?isOpen=api-keys"
}

function validateSettings(serverUrl, apiKey) {
    var url = normalizeServerUrl(serverUrl)
    var key = String(apiKey || "").trim()
    if (!url.length || !key.length) {
        return "incomplete"
    }
    if (!/^https?:\/\//i.test(url)) {
        return "The server URL must start with http:// or https://."
    }
    if (/\s/.test(url)) {
        return "The server URL cannot contain spaces."
    }
    if (/[\r\n"]/.test(key) || /\s/.test(key)) {
        return "The API key contains spaces or characters that cannot be used. Paste the key again."
    }
    return ""
}

function isSafeAssetId(assetId) {
    return /^[A-Za-z0-9-]+$/.test(String(assetId || ""))
}

function shQuote(value) {
    return "'" + String(value).replace(/'/g, "'\\''") + "'"
}

function normalizeList(value) {
    var out = []
    if (!value) {
        return out
    }
    var length = value.length || 0
    for (var i = 0; i < length; ++i) {
        var item = value[i]
        if (item !== undefined && item !== null && String(item).length > 0) {
            out.push(String(item))
        }
    }
    return out
}

function clampCacheLimit(value) {
    var limit = Number(value)
    if (!isFinite(limit)) {
        return 50
    }
    limit = Math.floor(limit)
    if (limit < 1) {
        return 1
    }
    return limit
}

function newCacheInstanceId() {
    var alphabet = "abcdefghijklmnopqrstuvwxyz0123456789"
    var id = "screen"
    for (var i = 0; i < 16; ++i) {
        id += alphabet.charAt(Math.floor(Math.random() * alphabet.length))
    }
    return id
}

function formatByteSize(bytes) {
    var size = Number(bytes) || 0
    if (size < 1024) {
        return size + " B"
    }
    if (size < 1024 * 1024) {
        return (size / 1024).toFixed(1) + " KB"
    }
    if (size < 1024 * 1024 * 1024) {
        return (size / (1024 * 1024)).toFixed(1) + " MB"
    }
    return (size / (1024 * 1024 * 1024)).toFixed(2) + " GB"
}

function responseMessage(text) {
    var raw = String(text || "")
    try {
        var parsed = JSON.parse(raw)
        if (parsed && typeof parsed.message === "string") {
            return parsed.message
        }
        if (parsed && Array.isArray(parsed.message)) {
            return parsed.message.join(" ")
        }
    } catch (error) {
        // The body is not JSON. Search the raw text instead.
    }
    return raw
}

function permissionsIn(text) {
    var found = []
    var source = String(text || "")
    var explicit = /Missing required permission:\s*([A-Za-z][A-Za-z0-9.]*)/gi
    var match
    while ((match = explicit.exec(source)) !== null) {
        if (found.indexOf(match[1]) < 0) {
            found.push(match[1])
        }
    }
    for (var i = 0; i < requiredPermissions.length; ++i) {
        var perm = requiredPermissions[i]
        var pattern = new RegExp("(^|[^A-Za-z0-9.])" + perm.replace(".", "\\.") + "([^A-Za-z0-9.]|$)")
        if (pattern.test(source) && found.indexOf(perm) < 0) {
            found.push(perm)
        }
    }
    return found
}

function permissionHint(missing) {
    var list = "asset.read, asset.view, asset.download, album.read, and tag.read"
    if (!missing.length) {
        return "The API key does not have permission for this request. Grant " + list + "."
    }
    return "The API key is missing " + missing.join(", ") + ". Grant " + list + "."
}

function basicHttpDetail(status, responseText) {
    if (!status) {
        return "Network error"
    }
    var detail = "HTTP " + status
    var text = String(responseText || "").replace(/\s+/g, " ").trim()
    if (text.length > 0 && text.length < 240 && text.indexOf("<html") === -1) {
        detail += ": " + text
    }
    return detail
}

function failureMessage(operation, status, responseText) {
    if (!status) {
        return "Network error"
    }
    if (status === 401) {
        return "The API key was rejected. Check that it is correct and has not been revoked."
    }
    if (status === 403) {
        var message = responseMessage(responseText)
        var missing = permissionsIn(message + "\n" + String(responseText || ""))
        if (!missing.length && operationPermission[operation]) {
            missing = [operationPermission[operation]]
        }
        return permissionHint(missing)
    }
    var prefix = {
        albums: "Could not list albums: ",
        tags: "Could not list tags: ",
        search: "Could not search assets: ",
        download: "Could not download image: "
    }
    return (prefix[operation] || "") + basicHttpDetail(status, responseText)
}
