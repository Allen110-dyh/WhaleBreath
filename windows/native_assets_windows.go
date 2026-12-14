package main

import (
	"errors"
	"github.com/wailsapp/go-webview2/pkg/edge"
)

// Exposes only generated artwork, never the user's plan or credential directory.
// DENY_CORS permits image display but denies scripted cross-origin resource reads.
var mappedAssetFolder string

func mapDesktopAssets(v *edge.Chromium) error {
	folder := mappedAssetFolder
	if folder == "" {
		var err error
		folder, err = prepareDesktopAssets(dir)
		if err != nil {
			return err
		}
		mappedAssetFolder = folder
	}
	mapping := v.GetICoreWebView2_3()
	if mapping == nil {
		return errors.New("请更新 Microsoft Edge WebView2 Runtime")
	}
	defer mapping.Release()
	return mapping.SetVirtualHostNameToFolderMapping(assetHost, folder, edge.COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY_CORS)
}
