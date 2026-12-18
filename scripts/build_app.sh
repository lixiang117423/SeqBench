#!/bin/bash
set -euo pipefail

# SeqBench 原生 macOS .app 打包脚本（含 AppIcon.icns 与完整 UTI 默认应用关联；禁 rm / 禁 /tmp）
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VERSION="${VERSION:-0.6.1}"
BREW_PREFIX="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
BUILD_DIR="${PROJECT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/SeqBench.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ASSET_RESOURCES="${PROJECT_DIR}/Resources"

mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${ASSET_RESOURCES}"

echo "== Generating macOS AppIcon.icns =="
TS="$(date '+%Y%m%d_%H%M%S')"
ICONSET_DIR="${HOME}/tmp/seqbench/iconset_${TS}/AppIcon.iconset"
mkdir -p "${ICONSET_DIR}"
swift "${PROJECT_DIR}/scripts/generate_icon.swift" "${ICONSET_DIR}"
/usr/bin/iconutil -c icns "${ICONSET_DIR}" -o "${ASSET_RESOURCES}/AppIcon.icns"
cp -f "${ASSET_RESOURCES}/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"

echo "== Building SeqBench (release) =="
cd "${PROJECT_DIR}"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/SeqBench"
if [ ! -f "${BIN_PATH}" ]; then
    echo "ERROR: Release binary not found at ${BIN_PATH}" >&2
    exit 1
fi

cp -f "${BIN_PATH}" "${MACOS_DIR}/SeqBench"
chmod +x "${MACOS_DIR}/SeqBench"

SDK_VER="$(xcrun --show-sdk-version)"
SDK_BUILD="$(xcrun --show-sdk-build-version)"
echo "== Stamping Mach-O LC_BUILD_VERSION sdk=${SDK_VER} for native macOS Liquid Glass =="
/usr/bin/vtool -set-build-version macos 14.0 "${SDK_VER}" -replace -output "${MACOS_DIR}/SeqBench" "${MACOS_DIR}/SeqBench"
otool -l "${MACOS_DIR}/SeqBench" | grep -A 4 'LC_BUILD_VERSION'

cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh_CN</string>
        <string>en</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>SeqBench</string>
    <key>CFBundleExecutable</key>
    <string>SeqBench</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>local.lixiang.seqbench</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SeqBench</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>16</string>
    <key>DTSDKName</key>
    <string>macosx${SDK_VER}</string>
    <key>DTSDKBuild</key>
    <string>${SDK_BUILD}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>SeqBench Workspace</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Owner</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>local.lixiang.seqbench.workspace</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>seqbench</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>FASTA / Alignment Sequence File</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>local.lixiang.seqbench.fasta</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>fa</string>
                <string>fasta</string>
                <string>fna</string>
                <string>faa</string>
                <string>fas</string>
                <string>aln</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>GenBank Sequence File</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>local.lixiang.seqbench.genbank</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>gb</string>
                <string>gbk</string>
                <string>genbank</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>SnapGene Sequence File</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>local.lixiang.seqbench.snapgene</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>dna</string>
                <string>prot</string>
                <string>rna</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Newick Phylogenetic Tree</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>local.lixiang.seqbench.newick</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>nwk</string>
                <string>newick</string>
                <string>tree</string>
                <string>treefile</string>
            </array>
        </dict>
    </array>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.lixiang.seqbench.workspace</string>
            <key>UTTypeDescription</key>
            <string>SeqBench Workspace Archive</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.data</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>seqbench</string>
                </array>
            </dict>
        </dict>
    </array>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.lixiang.seqbench.fasta</string>
            <key>UTTypeDescription</key>
            <string>FASTA Sequence File</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.plain-text</string>
                <string>public.text</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>fa</string>
                    <string>fasta</string>
                    <string>fna</string>
                    <string>faa</string>
                    <string>fas</string>
                    <string>aln</string>
                </array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.lixiang.seqbench.genbank</string>
            <key>UTTypeDescription</key>
            <string>GenBank Sequence File</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.plain-text</string>
                <string>public.text</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>gb</string>
                    <string>gbk</string>
                    <string>genbank</string>
                </array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.lixiang.seqbench.snapgene</string>
            <key>UTTypeDescription</key>
            <string>SnapGene Sequence File</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.data</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>dna</string>
                    <string>prot</string>
                    <string>rna</string>
                </array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>local.lixiang.seqbench.newick</string>
            <key>UTTypeDescription</key>
            <string>Newick Phylogenetic Tree</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.plain-text</string>
                <string>public.text</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>nwk</string>
                    <string>newick</string>
                    <string>tree</string>
                    <string>treefile</string>
                </array>
            </dict>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "== Embedding self-contained alignment & phylogeny engines (arm64) =="
ENGINES_DIR="${RESOURCES_DIR}/Engines"
ENGINES_BIN="${ENGINES_DIR}/bin"
ENGINES_LIB="${ENGINES_DIR}/lib"
ENGINES_MAFFT_LIBEXEC="${ENGINES_DIR}/libexec/mafft"
mkdir -p "${ENGINES_BIN}" "${ENGINES_LIB}" "${ENGINES_MAFFT_LIBEXEC}"

# 1. 复制 MUSCLE 5 / FastTree / Clustal Omega / IQ-TREE 3 / Kalign 4 / RAxML-NG 2 / HMMER 3.4
cp -Lf "${BREW_PREFIX}/bin/muscle" "${ENGINES_BIN}/muscle"
cp -Lf "${BREW_PREFIX}/bin/FastTree" "${ENGINES_BIN}/FastTree"
cp -Lf "${BREW_PREFIX}/bin/clustalo" "${ENGINES_BIN}/clustalo"
cp -Lf "${BREW_PREFIX}/bin/iqtree3" "${ENGINES_BIN}/iqtree3"
cp -Lf "${ASSET_RESOURCES}/Engines-arm64/kalign" "${ENGINES_BIN}/kalign"
cp -Lf "${ASSET_RESOURCES}/Engines-arm64/raxml-ng" "${ENGINES_BIN}/raxml-ng"
cp -Lf "${BREW_PREFIX}/bin/hmmsearch" "${ENGINES_BIN}/hmmsearch"
cp -Lf "${BREW_PREFIX}/bin/hmmscan" "${ENGINES_BIN}/hmmscan"
cp -Lf "${BREW_PREFIX}/bin/hmmpress" "${ENGINES_BIN}/hmmpress"
chmod u+w,a+x "${ENGINES_BIN}/muscle" "${ENGINES_BIN}/FastTree" "${ENGINES_BIN}/clustalo" "${ENGINES_BIN}/iqtree3" "${ENGINES_BIN}/kalign" "${ENGINES_BIN}/raxml-ng" "${ENGINES_BIN}/hmmsearch" "${ENGINES_BIN}/hmmscan" "${ENGINES_BIN}/hmmpress"

# 1b. 复制内置公开 Pfam 示例 HMM 模型与第三方协议声明
if [ -d "${ASSET_RESOURCES}/HMMProfiles" ]; then
    mkdir -p "${RESOURCES_DIR}/HMMProfiles"
    cp -f "${ASSET_RESOURCES}/HMMProfiles"/*.hmm "${RESOURCES_DIR}/HMMProfiles/" 2>/dev/null || true
fi
if [ -f "${PROJECT_DIR}/THIRD_PARTY_LICENSES.md" ]; then
    cp -f "${PROJECT_DIR}/THIRD_PARTY_LICENSES.md" "${RESOURCES_DIR}/THIRD_PARTY_LICENSES.md"
fi

# 2. 复制并便携化 MAFFT 主脚本与 libexec 全部助手程序
cp -Lf "${BREW_PREFIX}/bin/mafft" "${ENGINES_BIN}/mafft"
chmod u+w,a+x "${ENGINES_BIN}/mafft"
perl -i -pe 's#^(\s*)prefix=(/opt/homebrew|/usr/local)/.*$#$1prefix="\$(cd "\$(dirname "\$0")/../libexec/mafft" && pwd)"#' "${ENGINES_BIN}/mafft"
cp -Lf "${BREW_PREFIX}/opt/mafft/libexec/mafft"/* "${ENGINES_MAFFT_LIBEXEC}/"
chmod u+w,a+x "${ENGINES_MAFFT_LIBEXEC}"/*

# 3. 自动迭代收集并重定向所有非系统 Homebrew/local 动态库依赖
echo "== Bundling and relocating non-system dylibs =="
bundle_macho_deps() {
    local target_file="$1"
    local rel_lib_prefix="$2"
    local dep base copied_any=0

    while IFS= read -r dep; do
        [ -z "${dep}" ] && continue
        base="$(basename "${dep}")"
        if [ ! -f "${ENGINES_LIB}/${base}" ]; then
            if [ ! -f "${dep}" ]; then
                echo "ERROR: Referenced dylib not found: ${dep} (required by ${target_file})" >&2
                exit 1
            fi
            cp -Lf "${dep}" "${ENGINES_LIB}/${base}"
            chmod u+w "${ENGINES_LIB}/${base}"
            /usr/bin/install_name_tool -id "@loader_path/${base}" "${ENGINES_LIB}/${base}"
            copied_any=1
        fi
        /usr/bin/install_name_tool -change "${dep}" "${rel_lib_prefix}/${base}" "${target_file}"
    done < <(otool -L "${target_file}" | tail -n +2 | awk '{print $1}' | grep -E '^(/opt/homebrew|/usr/local)/.*\.dylib$' || true)

    return "${copied_any}"
}

PASS=0
while [ "${PASS}" -lt 8 ]; do
    PASS=$((PASS + 1))
    NEW_DEPS=0
    for f in "${ENGINES_BIN}"/*; do
        if [ -f "$f" ] && file "$f" | grep -q 'Mach-O'; then
            bundle_macho_deps "$f" "@executable_path/../lib" || NEW_DEPS=1
        fi
    done
    for f in "${ENGINES_MAFFT_LIBEXEC}"/*; do
        if [ -f "$f" ] && file "$f" | grep -q 'Mach-O'; then
            bundle_macho_deps "$f" "@executable_path/../../lib" || NEW_DEPS=1
        fi
    done
    for f in "${ENGINES_LIB}"/*; do
        if [ -f "$f" ] && file "$f" | grep -q 'Mach-O'; then
            bundle_macho_deps "$f" "@loader_path" || NEW_DEPS=1
        fi
    done
    if [ "${NEW_DEPS}" -eq 0 ]; then
        break
    fi
done

# 4. 严格门禁：确保全部内嵌 Mach-O 文件零残留 /opt/homebrew 或 /usr/local 依赖
echo "== Verifying zero external Homebrew/local dylib dependencies =="
LEAK_FOUND=0
for f in "${ENGINES_LIB}"/* "${ENGINES_BIN}"/* "${ENGINES_MAFFT_LIBEXEC}"/*; do
    if [ -f "$f" ] && file "$f" | grep -q 'Mach-O'; then
        if otool -L "$f" | tail -n +2 | grep -E '^\t.*(/opt/homebrew|/usr/local)'; then
            echo "ERROR: Non-portable dylib reference found in $f" >&2
            LEAK_FOUND=1
        fi
    fi
done
if [ "${LEAK_FOUND}" -ne 0 ]; then
    exit 1
fi

# 5. Apple Silicon 要求在 install_name_tool 后对每个内嵌 Mach-O 重签
echo "== Ad-hoc signing embedded engine binaries & dylibs =="
for f in "${ENGINES_LIB}"/* "${ENGINES_MAFFT_LIBEXEC}"/* "${ENGINES_BIN}"/*; do
    if [ -f "$f" ] && file "$f" | grep -q 'Mach-O'; then
        codesign --force --sign - "$f"
    fi
done

echo "== Ad-hoc signing SeqBench.app =="
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "== Package complete: ${APP_BUNDLE} =="
