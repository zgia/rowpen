#!/bin/sh
set -eu

catalogs="$SRCROOT/Resources/Localization"
resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
work="$DERIVED_FILE_DIR/InterfaceLocalization"
mkdir -p "$work"

for xib in "$SRCROOT"/Source/Interfaces/*.xib; do
    name=$(basename "$xib" .xib)
    mkdir -p "$resources/en.lproj"
    xcrun ibtool --module "$PRODUCT_MODULE_NAME" --minimum-deployment-target "$MACOSX_DEPLOYMENT_TARGET" \
        --compile "$resources/en.lproj/SA$name.nib" "$xib"
    xcrun ibtool --generate-strings-file "$work/$name.strings" "$xib"
    for language in zh-Hans zh-Hant; do
        table="$work/$name-$language.strings"
        "$BUILT_PRODUCTS_DIR/xibLocalizationPostprocessor" \
            "$catalogs/$language.lproj/Localizable.strings" "$work/$name.strings" "$table"
        mkdir -p "$resources/$language.lproj"
        xcrun ibtool --module "$PRODUCT_MODULE_NAME" --minimum-deployment-target "$MACOSX_DEPLOYMENT_TARGET" \
            --strings-file "$table" --compile "$resources/$language.lproj/SA$name.nib" "$xib"
    done
done
