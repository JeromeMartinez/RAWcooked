#!/usr/bin/env bash

script_path="${PWD}/test"
. ${script_path}/helpers.sh

test="sanitization"

# names of the decoded files never out of the output directory, also with a crafted file (directory traversals, absolute names, "\" on Windows):
# a package is encoded, then names are replaced (same size) in the Matroska file, for the files of a track and for an attachment

# ${1} with each occurrence of ${2} replaced by ${3} (same size), in ${4}
craft() {
    if [ "${#2}" -ne "${#3}" ] ; then
        fatal "internal" "crafted name '${3}' has not the size of '${2}'"
    fi
    A="${2}" B="${3}" perl -0777 -pe 'BEGIN { $a = $ENV{A}; $b = $ENV{B} } s/\Q$a\E/$b/g' "${1}" > "${4}" || fatal "internal" "perl command failed"
}

# decoding of ${1} in a deep output directory, the files are expected in it with the names ${2}..., and nothing elsewhere
check_decoded() {
    local mkv="${1}" name count
    shift
    rm -fr "${root}"
    mkdir -p "${output}" || fatal "internal" "mkdir command failed"
    run_rawcooked --decode "${mkv}" -o "${output}/"
    check_success "decoding failed" "decoded" || return
    for name in "${@}" ; do
        if [ -e "${output}/${name}" ] ; then
            echo "OK: ${test}/${mkv}, ${name} in the output directory" >&${fd}
        else
            echo "NOK: ${test}/${mkv}, ${name} missing in the output directory" >&${fd}
            status=1
        fi
    done
    count=$(( $(find "${root}" -type f | wc -l) - $(find "${output}" -type f | wc -l) ))
    if [ "${count}" -ne "0" ] ; then
        echo "NOK: ${test}/${mkv}, ${count} files written out of the output directory: $(find "${root}" -type f ! -path "${output}/*" | tr '\n' ' ')" >&${fd}
        status=1
    fi
    if [ -e "/tmp/sanitization_x.txt" ] ; then
        echo "NOK: ${test}/${mkv}, file written with an absolute name" >&${fd}
        rm -f "/tmp/sanitization_x.txt"
        status=1
    fi
}

source_dpx="$(ls "${files_path}/Formats/DPX/Flavors/RGBA_8_FilledA_BE/"*.dpx 2>/dev/null | head -n 1)"
if [ -z "${source_dpx}" ] ; then
    fatal "internal" "DPX file not found in the test files"
fi

pushd "${files_path}" >/dev/null 2>&1
    file="sanitize_pkg"
    root="${files_path}/sanitize_out"
    output="${root}/a/b/c/d/e" # 5 levels, as the directory traversals
    rm -fr "${file}" "${root}"
    mkdir -p "${file}" || fatal "internal" "mkdir command failed"
    for i in 1 2 3 ; do
        cp "${source_dpx}" "${file}/frame_000${i}.dpx" || fatal "internal" "cp command failed"
    done
    printf 'attachment\n' > "${file}/xxxxxx.txt" || fatal "internal" "printf command failed"

    for version in 1 2 ; do
        mkv="v${version}.mkv"
        run_rawcooked --output-version ${version} "${file}" -o "${mkv}"
        check_success "encoding failed" "encoded" || continue

        # names with directory traversals ("frame_01.dpx": the names of the other files of the track have the same mask, their last digit differs)
        craft "${mkv}" "${file}/xxxxxx.txt" "../../../../../evil.txt" "traversal_attachment_${mkv}"
        check_decoded "traversal_attachment_${mkv}" "evil.txt" "${file}/frame_0001.dpx"
        craft "${mkv}" "${file}/frame_0001.dpx" "../../../../../frame_01.dpx" "traversal_track_${mkv}"
        check_decoded "traversal_track_${mkv}" "frame_01.dpx" "frame_02.dpx" "frame_03.dpx" "${file}/xxxxxx.txt"

        # absolute names
        craft "${mkv}" "${file}/xxxxxx.txt" "/tmp/sanitization_x.txt" "absolute_attachment_${mkv}"
        check_decoded "absolute_attachment_${mkv}" "tmp/sanitization_x.txt"

        # "\" as path separator (Windows only, a valid character elsewhere)
        if test -n "${WINDOWS}" ; then
            craft "${mkv}" "${file}/frame_0001.dpx" '..\..\..\..\..\frame_01.dpx' "backslash_track_${mkv}"
            check_decoded "backslash_track_${mkv}" "frame_01.dpx" "frame_02.dpx" "frame_03.dpx"
        fi
    done

    rm -fr "${root}"
    clean
popd >/dev/null 2>&1

exit ${status}
