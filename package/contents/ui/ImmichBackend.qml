/*
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtCore
import QtQuick
import org.kde.plasma.plasma5support as P5Support
import "immichapi.js" as Api

// Talks to Immich from QML so the wallpaper package runs on every architecture.
// Album and search calls are small JSON requests. Original photos are written
// by curl into ~/.cache/plasma-wallpaper-immich and shown from that file.
Item {
    id: backend
    visible: false
    width: 0
    height: 0
    implicitWidth: 0
    implicitHeight: 0

    property string serverUrl: ""
    property string apiKey: ""
    property int showMode: 0
    property var selectedAlbumIds: []
    property var selectedTagIds: []
    property int slideIntervalSeconds: 900

    // The settings dialog lists albums and tags. Only the wallpaper downloads files for the slideshow.
    // Cache clearing follows the applied desktop configuration, not clicks in the dialog.
    property bool downloadImages: true
    property bool clearCacheWhenSelectionChanges: false
    property string cacheInstanceId: ""
    property int maxCachedPhotos: 50
    property int cachedPhotoCount: 0
    property double cachedPhotoBytes: 0
    property bool buildingCache: false
    property bool offlineMode: false
    property string appliedSelectionKey: ""
    property int buildCacheIndex: 0
    property var buildCacheIds: []
    signal cacheInstanceIdRequested(string instanceId)

    property bool loading: false
    property bool authenticated: false
    property int matchCount: 0
    property string localUrl: ""
    property string errorMessage: ""
    property var albums: []
    property var tags: []

    readonly property bool canNavigate: assetIds.length > 1

    property var assetIds: []
    property int currentAssetIndex: 0
    property int runId: 0
    property bool ready: false
    property string _cacheDir: ""
    property var commandQueue: []
    property bool commandRunning: false
    property var activeXhr: null
    property int requestSerial: 0
    property var searchFilterQueue: []
    property string activeSearchFilterId: ""
    property int searchPage: 1
    property var refreshBackupAssetIds: []
    property int refreshBackupIndex: 0
    property bool slideWasActive: false
    property int networkFailureStep: 0
    property bool wantsNetworkRetry: false
    property int imageDownloadRetries: 0

    function normalizeServerUrl(input) {
        return Api.normalizeServerUrl(input);
    }

    function apiBase() {
        return Api.apiBase(serverUrl);
    }

    function localPathFromLocation(value) {
        let text = String(value || "");
        if (text.indexOf("file://") === 0) {
            text = text.slice("file://".length);
            try {
                text = decodeURIComponent(text);
            } catch (error) {
                // Keep the raw path if a cache entry is not percent-encoded.
            }
        }
        return text;
    }

    function cacheDirectory() {
        if (_cacheDir.length > 0) {
            return _cacheDir;
        }
        const location = StandardPaths.writableLocation(StandardPaths.GenericCacheLocation);
        let path = localPathFromLocation(location);
        if (!path.length) {
            path = StandardPaths.writableLocation(StandardPaths.HomeLocation) + "/.cache";
            path = localPathFromLocation(path);
        }
        _cacheDir = path + "/plasma-wallpaper-immich";
        return _cacheDir;
    }

    function filesDirectory() {
        return cacheDirectory() + "/files";
    }

    function cacheScript() {
        return localPathFromLocation(Qt.resolvedUrl("../code/cachectl.sh"));
    }

    function ensureCacheInstance() {
        if (isSafeAssetId(cacheInstanceId) && cacheInstanceId.length > 0) {
            return cacheInstanceId;
        }
        const created = Api.newCacheInstanceId();
        cacheInstanceId = created;
        cacheInstanceIdRequested(created);
        return created;
    }

    function cacheLimit() {
        return Api.clampCacheLimit(maxCachedPhotos);
    }

    function runCacheTool(args, done) {
        const script = cacheScript();
        if (!script.length) {
            errorMessage = "Cache helper is missing from the wallpaper package.";
            if (done) {
                done({ "exit code": 1, stdout: "", stderr: errorMessage });
            }
            return;
        }
        runCommand("bash " + shQuote(script) + " " + args, function(data) {
            if ((data["exit code"] || 0) !== 0 && !buildingCache) {
                const detail = String(data["stderr"] || data["stdout"] || "").replace(/\s+/g, " ").trim();
                if (detail.length > 0) {
                    errorMessage = detail;
                }
            }
            if (done) {
                done(data);
            }
        });
    }

    function recordCachedAsset(assetId) {
        if (!isSafeAssetId(assetId)) {
            return;
        }
        const instance = ensureCacheInstance();
        runCacheTool("touch " + shQuote(cacheDirectory()) + " " + shQuote(instance) + " " + cacheLimit() + " " + shQuote(assetId), function() {
            refreshCacheStats();
        });
    }

    function trimCache() {
        const instance = ensureCacheInstance();
        runCacheTool("trim " + shQuote(cacheDirectory()) + " " + shQuote(instance) + " " + cacheLimit(), function() {
            refreshCacheStats();
        });
    }

    function clearCache(done) {
        const instance = ensureCacheInstance();
        runCacheTool("clear " + shQuote(cacheDirectory()) + " " + shQuote(instance), function() {
            refreshCacheStats();
            if (done) {
                done();
            }
        });
    }

    function refreshCacheStats() {
        const instance = ensureCacheInstance();
        runCacheTool("stat " + shQuote(cacheDirectory()) + " " + shQuote(instance), function(data) {
            const parts = String(data["stdout"] || "").trim().split(/\s+/);
            cachedPhotoCount = Number(parts[0]) || 0;
            cachedPhotoBytes = Number(parts[1]) || 0;
        });
    }

    function buildCache() {
        if (buildingCache) {
            return;
        }
        const limit = cacheLimit();
        const ids = [];
        for (let i = 0; i < assetIds.length && ids.length < limit; ++i) {
            if (isSafeAssetId(assetIds[i])) {
                ids.push(assetIds[i]);
            }
        }
        if (!ids.length) {
            errorMessage = "No photos to cache yet. Check the server and filters, then try again.";
            return;
        }
        buildingCache = true;
        buildCacheIds = ids;
        buildCacheIndex = 0;
        errorMessage = "";
        downloadBuildItem();
    }

    function downloadBuildItem() {
        if (!buildingCache) {
            return;
        }
        if (buildCacheIndex >= buildCacheIds.length) {
            buildingCache = false;
            refreshCacheStats();
            return;
        }
        const assetId = buildCacheIds[buildCacheIndex];
        prefetchAsset(assetId, function(ok) {
            if (!ok) {
                buildingCache = false;
                refreshCacheStats();
                return;
            }
            buildCacheIndex += 1;
            downloadBuildItem();
        });
    }

    function prefetchAsset(assetId, done) {
        findCachedFile(assetId, function(existing) {
            if (existing.length > 0) {
                recordCachedAsset(assetId);
                done(true);
                return;
            }
            const base = apiBase();
            if (!base.length) {
                errorMessage = "Server URL is empty";
                done(false);
                return;
            }
            writeCurlConfig(function(ok, detail) {
                if (!ok) {
                    errorMessage = detail;
                    done(false);
                    return;
                }
                const url = base + "/assets/" + assetId + "/original";
                runCommand(downloadScript(assetId, url, false), function(data) {
                    if ((data["exit code"] || 0) !== 0) {
                        errorMessage = curlFailureMessage(data);
                        done(false);
                        return;
                    }
                    recordCachedAsset(assetId);
                    done(true);
                });
            });
        });
    }

    function markerPath() {
        return cacheDirectory() + "/last_wallpaper.url";
    }

    function curlConfigPath() {
        return cacheDirectory() + "/curl.cfg";
    }

    function pathToFileUrl(path) {
        return "file://" + encodeURI(path);
    }

    function shQuote(value) {
        return Api.shQuote(value);
    }

    function isSafeAssetId(assetId) {
        return Api.isSafeAssetId(assetId);
    }

    function normalizeList(value) {
        return Api.normalizeList(value);
    }

    function sameList(left, right) {
        if (left.length !== right.length) {
            return false;
        }
        for (let i = 0; i < left.length; ++i) {
            if (left[i] !== right[i]) {
                return false;
            }
        }
        return true;
    }

    function httpDetail(xhr, operation) {
        return Api.failureMessage(operation || "", xhr ? xhr.status : 0, xhr ? xhr.responseText : "");
    }

    function commandOutput(data) {
        return data ? data : {};
    }

    function runCommand(command, callback) {
        commandQueue.push({
            command: command,
            callback: callback,
            id: runId
        });
        pumpQueue();
    }

    function pumpQueue() {
        if (commandRunning) {
            return;
        }
        while (commandQueue.length > 0 && commandQueue[0].id !== runId) {
            commandQueue.shift();
        }
        if (commandQueue.length === 0) {
            return;
        }
        commandRunning = true;
        commandRunner.connectSource(commandQueue[0].command);
    }

    function finishCommand(sourceName, data) {
        commandRunner.disconnectSource(sourceName);
        const job = commandQueue.length > 0 ? commandQueue.shift() : null;
        commandRunning = false;
        if (job && job.id === runId && job.callback) {
            job.callback(commandOutput(data));
        }
        pumpQueue();
    }

    function invalidateWork() {
        runId += 1;
        requestSerial += 1;
        if (activeXhr) {
            activeXhr.onreadystatechange = null;
            activeXhr.abort();
            activeXhr = null;
        }
        imageRetryTimer.stop();
        // The API key file is only needed while curl is running.
        runCommand("rm -f " + shQuote(curlConfigPath()), function() {});
    }

    function requestJson(method, path, body, operation, onOk, onFail) {
        const serial = requestSerial;
        const base = apiBase();
        if (!base.length) {
            onFail("Server URL is empty");
            return;
        }
        if (activeXhr) {
            activeXhr.onreadystatechange = null;
            activeXhr.abort();
            activeXhr = null;
        }
        const xhr = new XMLHttpRequest();
        activeXhr = xhr;
        xhr.open(method, base + path);
        xhr.setRequestHeader("Accept", "application/json");
        xhr.setRequestHeader("x-api-key", apiKey.trim());
        if (body !== null && body !== undefined) {
            xhr.setRequestHeader("Content-Type", "application/json");
        }
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (serial !== requestSerial) {
                return;
            }
            if (activeXhr === xhr) {
                activeXhr = null;
            }
            if (xhr.status >= 200 && xhr.status < 300) {
                let payload = null;
                try {
                    payload = JSON.parse(xhr.responseText || "null");
                } catch (error) {
                    onFail("The server did not return JSON");
                    return;
                }
                onOk(payload);
                return;
            }
            if (xhr.status === 401 || xhr.status === 403) {
                authenticated = false;
            }
            onFail(Api.failureMessage(operation, xhr.status, xhr.responseText));
        };
        if (body !== null && body !== undefined) {
            xhr.send(JSON.stringify(body));
        } else {
            xhr.send();
        }
    }

    function restoreLastWallpaper(done) {
        if (!downloadImages) {
            done();
            return;
        }
        runCommand("cat " + shQuote(markerPath()), function(data) {
            if ((data["exit code"] || 0) !== 0) {
                done();
                return;
            }
            const stored = String(data["stdout"] || "").trim();
            const filePath = localPathFromLocation(stored);
            if (!filePath.length) {
                done();
                return;
            }
            runCommand("test -s " + shQuote(filePath), function(check) {
                if ((check["exit code"] || 0) === 0) {
                    localUrl = stored.indexOf("file://") === 0 ? stored : pathToFileUrl(filePath);
                } else {
                    runCommand("rm -f " + shQuote(markerPath()), function() {});
                }
                done();
            });
        });
    }

    function clearDisplayedImage() {
        if (!downloadImages) {
            return;
        }
        localUrl = "";
        runCommand("rm -f " + shQuote(markerPath()), function() {});
    }

    function rememberPath(path, done) {
        localUrl = pathToFileUrl(path);
        runCommand("printf '%s' " + shQuote(path) + " > " + shQuote(markerPath()), function(data) {
            if (done) {
                done((data["exit code"] || 0) === 0);
            }
        });
    }

    function scheduleRefresh() {
        if (!ready) {
            return;
        }
        networkFailureStep = 0;
        wantsNetworkRetry = false;
        retryTimer.stop();
        debounceTimer.restart();
    }

    function refreshAlbums() {
        networkFailureStep = 0;
        wantsNetworkRetry = false;
        retryTimer.stop();
        debounceTimer.stop();
        performRefresh();
    }

    function selectionKey() {
        return [
            normalizeServerUrl(serverUrl),
            String(showMode),
            normalizeList(selectedAlbumIds).join("\n"),
            normalizeList(selectedTagIds).join("\n")
        ].join("\u0000");
    }

    function performRefresh() {
        slideWasActive = slideTimer.running;
        slideTimer.stop();
        debounceTimer.stop();

        const problem = Api.validateSettings(serverUrl, apiKey);
        if (problem) {
            invalidateWork();
            authenticated = false;
            matchCount = 0;
            loading = false;
            albums = [];
            tags = [];
            assetIds = [];
            offlineMode = false;
            networkFailureStep = 0;
            wantsNetworkRetry = false;
            retryTimer.stop();
            if (problem === "incomplete") {
                errorMessage = "";
                clearDisplayedImage();
            } else {
                errorMessage = problem;
            }
            return;
        }

        const key = selectionKey();
        const selectionChanged = appliedSelectionKey.length > 0 && appliedSelectionKey !== key;
        appliedSelectionKey = key;
        if (selectionChanged && clearCacheWhenSelectionChanges) {
            refreshBackupAssetIds = [];
            assetIds = [];
            offlineMode = false;
            cachedPhotoCount = 0;
            cachedPhotoBytes = 0;
            clearCache(function() {
                beginServerRefresh();
            });
            return;
        }
        beginServerRefresh();
    }

    function beginServerRefresh() {
        invalidateWork();
        authenticated = true;
        matchCount = 0;
        errorMessage = "";
        loading = true;
        imageDownloadRetries = 0;
        refreshBackupAssetIds = assetIds.slice();
        refreshBackupIndex = currentAssetIndex;
        assetIds = [];
        searchFilterQueue = [];
        activeSearchFilterId = "";
        searchPage = 1;
        currentAssetIndex = 0;
        offlineMode = false;
        startFetchAlbumList();
    }

    function failRefresh(message) {
        loading = false;
        errorMessage = message;
        wantsNetworkRetry = true;
        if (assetIds.length === 0 && refreshBackupAssetIds.length > 0) {
            assetIds = refreshBackupAssetIds.slice();
            const last = assetIds.length - 1;
            currentAssetIndex = Math.max(0, Math.min(refreshBackupIndex, last));
            matchCount = assetIds.length;
            if (downloadImages && slideWasActive && assetIds.length > 0 && slideIntervalSeconds > 0) {
                slideTimer.start();
            }
        }
        if (downloadImages && assetIds.length === 0) {
            loadOfflineCache();
            return;
        }
        scheduleNetworkRetry();
    }

    function loadOfflineCache() {
        const instance = ensureCacheInstance();
        runCacheTool("list " + shQuote(cacheDirectory()) + " " + shQuote(instance), function(data) {
            const ids = [];
            const lines = String(data["stdout"] || "").split("\n");
            for (let i = 0; i < lines.length; ++i) {
                const id = lines[i].trim();
                if (isSafeAssetId(id)) {
                    ids.push(id);
                }
            }
            if (!ids.length) {
                scheduleNetworkRetry();
                return;
            }
            for (let i = ids.length - 1; i > 0; --i) {
                const swap = Math.floor(Math.random() * (i + 1));
                const hold = ids[i];
                ids[i] = ids[swap];
                ids[swap] = hold;
            }
            assetIds = ids;
            currentAssetIndex = 0;
            matchCount = ids.length;
            offlineMode = true;
            errorMessage = "Server is unavailable. Showing downloaded photos for the current selection.";
            showOfflineAt(0, ids.length);
            if (slideIntervalSeconds > 0) {
                slideTimer.start();
            }
            scheduleNetworkRetry();
        });
    }

    function showOfflineAt(index, remaining) {
        if (!assetIds.length || remaining <= 0) {
            loading = false;
            return;
        }
        currentAssetIndex = index % assetIds.length;
        const assetId = assetIds[currentAssetIndex];
        findCachedFile(assetId, function(existing) {
            if (existing.length > 0) {
                showCachedFile(assetId, existing);
                return;
            }
            showOfflineAt(currentAssetIndex + 1, remaining - 1);
        });
    }

    function scheduleNetworkRetry() {
        if (networkFailureStep >= 12) {
            return;
        }
        networkFailureStep += 1;
        const delayMs = Math.min(300000, 5000 * Math.pow(2, Math.min(networkFailureStep - 1, 6)));
        retryTimer.interval = delayMs;
        retryTimer.restart();
    }

    function asObjectArray(payload, key) {
        if (Array.isArray(payload)) {
            return payload;
        }
        if (payload && Array.isArray(payload[key])) {
            return payload[key];
        }
        return [];
    }

    function startFetchAlbumList() {
        requestJson("GET", "/albums", null, "albums", function(payload) {
            const rows = [];
            const list = asObjectArray(payload, "albums");
            for (let i = 0; i < list.length; ++i) {
                const entry = list[i] || {};
                const id = String(entry.id || "");
                let name = String(entry.albumName || entry.name || "");
                if (!name.length) {
                    name = id;
                }
                if (id.length) {
                    rows.push({
                        id: id,
                        name: name
                    });
                }
            }
            albums = rows;
            startFetchTagList();
        }, function(detail) {
            failRefresh(detail);
        });
    }

    function startFetchTagList() {
        requestJson("GET", "/tags", null, "tags", function(payload) {
            const rows = [];
            const list = asObjectArray(payload, "tags");
            for (let i = 0; i < list.length; ++i) {
                const entry = list[i] || {};
                const id = String(entry.id || "");
                let name = String(entry.value || entry.name || "");
                if (!name.length) {
                    name = id;
                }
                if (id.length) {
                    rows.push({
                        id: id,
                        name: name
                    });
                }
            }
            tags = rows;
            beginAssetSearch();
        }, function(detail) {
            failRefresh(detail);
        });
    }

    function tagNameForId(tagId) {
        for (let i = 0; i < tags.length; ++i) {
            if (String(tags[i].id) === tagId) {
                return String(tags[i].name || "");
            }
        }
        return "";
    }

    function beginAssetSearch() {
        if (showMode === 0 && selectedAlbumIds.length === 0) {
            matchCount = 0;
            loading = false;
            errorMessage = "Select at least one album in the wallpaper settings.";
            slideTimer.stop();
            clearDisplayedImage();
            return;
        }
        if (showMode === 1 && selectedTagIds.length === 0) {
            matchCount = 0;
            loading = false;
            errorMessage = "Select at least one tag in the wallpaper settings.";
            slideTimer.stop();
            clearDisplayedImage();
            return;
        }

        assetIds = [];
        matchCount = 0;
        searchFilterQueue = [];
        activeSearchFilterId = "";
        if (showMode === 0 && selectedAlbumIds.length > 1) {
            searchFilterQueue = selectedAlbumIds.slice();
            startNextSearchBatch();
            return;
        }
        if (showMode === 1 && selectedTagIds.length > 1) {
            searchFilterQueue = selectedTagIds.slice();
            startNextSearchBatch();
            return;
        }
        searchPage = 1;
        startSearchAssetsPage(searchPage);
    }

    function startNextSearchBatch() {
        if (searchFilterQueue.length === 0) {
            finishAssetCollection();
            return;
        }
        const remaining = searchFilterQueue.slice();
        activeSearchFilterId = remaining.shift();
        searchFilterQueue = remaining;
        searchPage = 1;
        startSearchAssetsPage(searchPage);
    }

    function searchBody(page) {
        const body = {
            page: page,
            size: 500,
            type: "IMAGE"
        };
        if (showMode === 0) {
            body.albumIds = activeSearchFilterId.length ? [activeSearchFilterId] : selectedAlbumIds.slice();
        } else if (showMode === 1) {
            const ids = activeSearchFilterId.length ? [activeSearchFilterId] : selectedTagIds.slice();
            const names = [];
            for (let i = 0; i < ids.length; ++i) {
                const name = tagNameForId(ids[i]);
                if (name.length) {
                    names.push(name);
                }
            }
            // tagIds is the current Immich field. tags (names) covers older servers.
            body.tagIds = ids;
            if (names.length) {
                body.tags = names;
            }
        } else if (showMode === 2) {
            body.isFavorite = true;
        }
        return body;
    }

    function startSearchAssetsPage(page) {
        requestJson("POST", "/search/metadata", searchBody(page), "search", function(payload) {
            const assetsValue = payload ? payload.assets : null;
            let items = [];
            let hasNext = false;
            if (Array.isArray(assetsValue)) {
                items = assetsValue;
            } else if (assetsValue && typeof assetsValue === "object") {
                if (Array.isArray(assetsValue.items)) {
                    items = assetsValue.items;
                } else if (Array.isArray(assetsValue.assets)) {
                    items = assetsValue.assets;
                }
                hasNext = Boolean(assetsValue.hasNextPage || assetsValue.nextPage);
                const totalPages = Number(assetsValue.totalPages || 0);
                const currentPage = Number(assetsValue.page || page);
                if (totalPages > 0 && currentPage < totalPages) {
                    hasNext = true;
                }
            }

            const seen = {};
            const collected = assetIds.slice();
            for (let i = 0; i < collected.length; ++i) {
                seen[collected[i]] = true;
            }
            for (let j = 0; j < items.length; ++j) {
                const entry = items[j] || {};
                if (String(entry.type || "") === "VIDEO") {
                    continue;
                }
                const id = String(entry.id || "");
                if (id.length && !seen[id]) {
                    seen[id] = true;
                    collected.push(id);
                }
            }
            assetIds = collected;

            if (hasNext) {
                searchPage += 1;
                startSearchAssetsPage(searchPage);
                return;
            }
            if (searchFilterQueue.length > 0) {
                startNextSearchBatch();
                return;
            }
            activeSearchFilterId = "";
            finishAssetCollection();
        }, function(detail) {
            failRefresh(detail);
        });
    }

    function finishAssetCollection() {
        offlineMode = false;
        if (assetIds.length === 0) {
            matchCount = 0;
            loading = false;
            if (showMode === 0) {
                errorMessage = "No photos found in the selected albums.";
            } else if (showMode === 1) {
                errorMessage = "No photos found for the selected tags.";
            } else if (showMode === 2) {
                errorMessage = "No favorite photos found.";
            } else {
                errorMessage = "No photos found.";
            }
            slideTimer.stop();
            return;
        }

        const shuffled = assetIds.slice();
        for (let i = shuffled.length - 1; i > 0; --i) {
            const swap = Math.floor(Math.random() * (i + 1));
            const hold = shuffled[i];
            shuffled[i] = shuffled[swap];
            shuffled[swap] = hold;
        }
        assetIds = shuffled;
        currentAssetIndex = 0;
        matchCount = assetIds.length;
        if (!downloadImages) {
            loading = false;
            errorMessage = "";
            return;
        }
        startDownloadCurrentAsset();
    }

    function nextImage() {
        if (assetIds.length <= 1) {
            return;
        }
        currentAssetIndex = (currentAssetIndex + 1) % assetIds.length;
        imageDownloadRetries = 0;
        slideTimer.stop();
        invalidateWork();
        startDownloadCurrentAsset();
    }

    function previousImage() {
        if (assetIds.length <= 1) {
            return;
        }
        currentAssetIndex = (currentAssetIndex - 1 + assetIds.length) % assetIds.length;
        imageDownloadRetries = 0;
        slideTimer.stop();
        invalidateWork();
        startDownloadCurrentAsset();
    }

    function advanceSlide() {
        if (assetIds.length <= 1) {
            return;
        }
        currentAssetIndex = (currentAssetIndex + 1) % assetIds.length;
        imageDownloadRetries = 0;
        loading = true;
        invalidateWork();
        startDownloadCurrentAsset();
    }

    function showCachedFile(assetId, path) {
        imageDownloadRetries = 0;
        networkFailureStep = 0;
        wantsNetworkRetry = false;
        retryTimer.stop();
        rememberPath(path, function() {
            recordCachedAsset(assetId);
            loading = false;
            errorMessage = "";
            if (!slideTimer.running && slideIntervalSeconds > 0 && downloadImages) {
                slideTimer.start();
            }
        });
    }

    function findCachedFile(assetId, done) {
        if (!isSafeAssetId(assetId)) {
            done("");
            return;
        }
        const command = "for ext in .jpg .png .webp .gif .heic; do f="
            + shQuote(filesDirectory()) + "/" + assetId
            + "$ext; if [ -s \"$f\" ]; then printf '%s' \"$f\"; exit 0; fi; done; exit 1";
        runCommand(command, function(data) {
            if ((data["exit code"] || 0) === 0) {
                done(String(data["stdout"] || "").trim());
            } else {
                done("");
            }
        });
    }

    function curlFailureMessage(data) {
        const stderr = String(data["stderr"] || "").replace(/\s+/g, " ").trim();
        if (stderr.indexOf("curl: command not found") !== -1 || stderr.indexOf("curl: not found") !== -1 || (data["exit code"] || 0) === 127) {
            return "curl is required to download photos. Install curl and try again.";
        }
        if (stderr.indexOf("401") !== -1) {
            return Api.failureMessage("download", 401, stderr);
        }
        if (stderr.indexOf("403") !== -1) {
            return Api.failureMessage("download", 403, stderr);
        }
        if (stderr.length > 180) {
            return stderr.slice(0, 177) + "...";
        }
        if (stderr.length > 0) {
            return stderr;
        }
        return "curl exited with status " + (data["exit code"] || 1);
    }

    function writeCurlConfig(done) {
        const key = apiKey.trim();
        if (/[\r\n"]/.test(key)) {
            done(false, "The API key contains characters that cannot be stored in the curl config.");
            return;
        }
        const body = "header = \"x-api-key: " + key + "\"\n";
        const command = "umask 077 && mkdir -p " + shQuote(cacheDirectory())
            + " && printf '%s' " + shQuote(body) + " > " + shQuote(curlConfigPath());
        runCommand(command, function(data) {
            if ((data["exit code"] || 0) !== 0) {
                done(false, curlFailureMessage(data));
                return;
            }
            done(true, "");
        });
    }

    function downloadScript(assetId, url, writeMarker) {
        const files = shQuote(filesDirectory());
        const lines = [
            "set -eu",
            "mkdir -p " + files,
            "hdr=$(mktemp)",
            "part=" + files + "/" + assetId + ".part",
            "cfg=" + shQuote(curlConfigPath()),
            "trap 'rm -f \"$hdr\" \"$part\" \"$cfg\"' EXIT",
            "curl --fail --location --silent --show-error --connect-timeout 15 --max-time 300 --config \"$cfg\" --dump-header \"$hdr\" --output \"$part\" " + shQuote(url),
            "mime=$(grep -i '^content-type:' \"$hdr\" | tail -n 1 | cut -d: -f2- | cut -d';' -f1 | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')",
            "case \"$mime\" in",
            "image/png) ext=.png ;;",
            "image/webp) ext=.webp ;;",
            "image/gif) ext=.gif ;;",
            "image/heic|image/heif) ext=.heic ;;",
            "*) ext=.jpg ;;",
            "esac",
            "out=" + files + "/" + assetId + "$ext",
            "rm -f " + files + "/" + assetId + ".jpg " + files + "/" + assetId + ".png " + files + "/" + assetId + ".webp " + files + "/" + assetId + ".gif " + files + "/" + assetId + ".heic",
            "mv \"$part\" \"$out\"",
            "test -s \"$out\""
        ];
        if (writeMarker) {
            lines.push("printf '%s' \"$out\" > " + shQuote(markerPath()));
        }
        lines.push("printf '%s' \"$out\"");
        return lines.join("\n");
    }

    function downloadFailed(message) {
        if (imageDownloadRetries < 3) {
            imageDownloadRetries += 1;
            errorMessage = "Image download failed, retrying… (" + imageDownloadRetries + "/3)";
            const serial = runId;
            imageRetryTimer.serial = serial;
            imageRetryTimer.restart();
            return;
        }
        imageDownloadRetries = 0;
        loading = false;
        errorMessage = "Could not download image: " + message;
        wantsNetworkRetry = true;
        loadOfflineCache();
    }

    function startDownloadCurrentAsset() {
        if (!downloadImages) {
            loading = false;
            return;
        }
        if (assetIds.length === 0) {
            loading = false;
            return;
        }
        const assetId = assetIds[currentAssetIndex];
        if (!isSafeAssetId(assetId)) {
            loading = false;
            errorMessage = "Could not download image: unexpected asset id.";
            return;
        }
        loading = true;
        if (offlineMode) {
            showOfflineAt(currentAssetIndex, assetIds.length);
            return;
        }
        const serial = runId;
        findCachedFile(assetId, function(existing) {
            if (serial !== runId) {
                return;
            }
            if (existing.length > 0) {
                showCachedFile(assetId, existing);
                return;
            }
            const base = apiBase();
            writeCurlConfig(function(ok, detail) {
                if (serial !== runId) {
                    return;
                }
                if (!ok) {
                    downloadFailed(detail);
                    return;
                }
                const url = base + "/assets/" + assetId + "/original";
                runCommand(downloadScript(assetId, url, true), function(data) {
                    if (serial !== runId) {
                        return;
                    }
                    if ((data["exit code"] || 0) !== 0) {
                        downloadFailed(curlFailureMessage(data));
                        return;
                    }
                    const path = String(data["stdout"] || "").trim();
                    if (!path.length) {
                        downloadFailed("curl did not report a saved file");
                        return;
                    }
                    showCachedFile(assetId, path);
                });
            });
        });
    }

    onServerUrlChanged: scheduleRefresh()
    onApiKeyChanged: scheduleRefresh()
    onShowModeChanged: {
        if (showMode < 0 || showMode > 3) {
            showMode = Math.max(0, Math.min(3, showMode));
            return;
        }
        scheduleRefresh();
    }
    onSelectedAlbumIdsChanged: {
        const next = normalizeList(selectedAlbumIds);
        if (!sameList(next, selectedAlbumIds)) {
            selectedAlbumIds = next;
            return;
        }
        scheduleRefresh();
    }
    onSelectedTagIdsChanged: {
        const next = normalizeList(selectedTagIds);
        if (!sameList(next, selectedTagIds)) {
            selectedTagIds = next;
            return;
        }
        scheduleRefresh();
    }
    onSlideIntervalSecondsChanged: {
        if (slideIntervalSeconds < 30) {
            slideIntervalSeconds = 30;
        }
    }
    onMaxCachedPhotosChanged: {
        if (!ready) {
            return;
        }
        if (maxCachedPhotos < 1) {
            maxCachedPhotos = 1;
            return;
        }
        trimCache();
    }

    Component.onCompleted: {
        ready = true;
        refreshCacheStats();
        restoreLastWallpaper(function() {
            performRefresh();
        });
    }

    Component.onDestruction: {
        runId += 1;
        requestSerial += 1;
        if (activeXhr) {
            activeXhr.onreadystatechange = null;
            activeXhr.abort();
            activeXhr = null;
        }
    }

    Timer {
        id: slideTimer
        interval: Math.max(30, backend.slideIntervalSeconds) * 1000
        repeat: true
        onTriggered: backend.advanceSlide()
    }

    Timer {
        id: debounceTimer
        interval: 400
        repeat: false
        onTriggered: backend.performRefresh()
    }

    Timer {
        id: retryTimer
        repeat: false
        onTriggered: backend.performRefresh()
    }

    Timer {
        id: imageRetryTimer
        property int serial: 0
        interval: 4000
        repeat: false
        onTriggered: {
            if (serial === backend.runId) {
                backend.startDownloadCurrentAsset();
            }
        }
    }

    P5Support.DataSource {
        id: commandRunner
        engine: "executable"
        connectedSources: []
        interval: 0
        onNewData: function(sourceName, data) {
            backend.finishCommand(sourceName, data);
        }
    }
}
