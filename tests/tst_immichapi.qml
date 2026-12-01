/*
    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtTest
import "../package/contents/ui/immichapi.js" as Api

TestCase {
    name: "immichapi"
    when: windowShown

    function test_normalizeServerUrl() {
        compare(Api.normalizeServerUrl("  "), "")
        compare(Api.normalizeServerUrl("photos.example.com"), "https://photos.example.com")
        compare(Api.normalizeServerUrl("https://photos.example.com///"), "https://photos.example.com")
        compare(Api.normalizeServerUrl("HTTP://photos.example.com"), "HTTP://photos.example.com")
        compare(Api.normalizeServerUrl(" ftp://files.example.com "), "ftp://files.example.com")
    }

    function test_apiBase() {
        compare(Api.apiBase(""), "")
        compare(Api.apiBase("photos.example.com"), "https://photos.example.com/api")
        compare(Api.apiBase("https://photos.example.com/api/"), "https://photos.example.com/api")
        compare(Api.apiBase("https://photos.example.com/API"), "https://photos.example.com/API")
        compare(Api.apiKeysPageUrl("https://photos.example.com"),
                "https://photos.example.com/user-settings?isOpen=api-keys")
        compare(Api.apiKeysPageUrl("https://photos.example.com/api/"),
                "https://photos.example.com/user-settings?isOpen=api-keys")
        compare(Api.apiKeysPageUrl(""), "")
        compare(Api.apiKeysPageUrl("ftp://photos.example.com"), "")
    }

    function test_validateSettings_acceptsANormalKey() {
        compare(Api.validateSettings("https://photos.example.com", "abcDEF0123-_"), "")
    }

    function test_validateSettings_treatsBlankFieldsAsIncomplete() {
        compare(Api.validateSettings("", "secret"), "incomplete")
        compare(Api.validateSettings("https://photos.example.com", "   "), "incomplete")
    }

    function test_validateSettings_rejectsUnsafeInput() {
        compare(Api.validateSettings("ftp://photos.example.com", "secret"),
                "The server URL must start with http:// or https://.")
        compare(Api.validateSettings("https://photos example.com", "secret"),
                "The server URL cannot contain spaces.")
        compare(Api.validateSettings("https://photos.example.com", "bad\"key"),
                "The API key contains spaces or characters that cannot be used. Paste the key again.")
        compare(Api.validateSettings("https://photos.example.com", "bad key"),
                "The API key contains spaces or characters that cannot be used. Paste the key again.")
        compare(Api.validateSettings("https://photos.example.com", "line1\nline2"),
                "The API key contains spaces or characters that cannot be used. Paste the key again.")
    }

    function test_assetIdAndShellQuoting() {
        verify(Api.isSafeAssetId("01234567-89ab-cdef-0123-456789abcdef"))
        verify(!Api.isSafeAssetId(""))
        verify(!Api.isSafeAssetId("../etc/passwd"))
        verify(!Api.isSafeAssetId("id;rm -rf"))
        compare(Api.shQuote("simple"), "'simple'")
        compare(Api.shQuote("o'brien"), "'o'\\''brien'")
        compare(Api.normalizeList([" album ", "", null]).join("|"), " album ")
    }

    function test_rejectedApiKey() {
        compare(Api.failureMessage("albums", 401, ""),
                "The API key was rejected. Check that it is correct and has not been revoked.")
    }

    function test_missingPermissionFromImmichJson() {
        var body = JSON.stringify({
            message: "Missing required permission: album.read",
            error: "Forbidden",
            statusCode: 403
        })
        var message = Api.failureMessage("albums", 403, body)
        verify(message.indexOf("missing album.read") >= 0)
        verify(message.indexOf("asset.view") >= 0)
        verify(message.indexOf("asset.download") >= 0)
        verify(message.indexOf("tag.read") >= 0)
    }

    function test_missingPermissionFallsBackToTheOperation() {
        var albums = Api.failureMessage("albums", 403, "")
        var tags = Api.failureMessage("tags", 403, "")
        var search = Api.failureMessage("search", 403, "Forbidden")
        var download = Api.failureMessage("download", 403, "The requested URL returned error: 403")
        verify(albums.indexOf("missing album.read") >= 0)
        verify(tags.indexOf("missing tag.read") >= 0)
        verify(search.indexOf("missing asset.read") >= 0)
        verify(download.indexOf("missing asset.download") >= 0)
        verify(search.indexOf("asset.reading") < 0)
    }

    function test_otherHttpErrorsStaySpecific() {
        compare(Api.failureMessage("search", 0, ""), "Network error")
        compare(Api.failureMessage("search", 500, "upstream failed"),
                "Could not search assets: HTTP 500: upstream failed")
        compare(Api.failureMessage("albums", 502, "<html><body>bad gateway</body></html>"),
                "Could not list albums: HTTP 502")
    }

    function test_cacheLimitCannotBeLessThanOne() {
        compare(Api.clampCacheLimit(50), 50)
        compare(Api.clampCacheLimit(1), 1)
        compare(Api.clampCacheLimit(0), 1)
        compare(Api.clampCacheLimit(-4), 1)
        compare(Api.clampCacheLimit(3.9), 3)
        verify(Api.isSafeAssetId(Api.newCacheInstanceId()))
        compare(Api.formatByteSize(1536), "1.5 KB")
    }
}
