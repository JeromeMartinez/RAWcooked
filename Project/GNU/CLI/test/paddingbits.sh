#!/usr/bin/env bash

script_path="${PWD}/test"
. ${script_path}/helpers.sh

while read line ; do
    read -r entry filetomodify want options <<< "${line}"
    file="${entry##*/}"
    path="${entry%/*}"
    test="${file} $filetomodify $options"

    pushd "${files_path}/${path}" >/dev/null 2>&1
        if [ "${filetomodify}" != "X" ] ; then
          filenametomodify=$(ls ${file} | sed -n ${filetomodify}p)
          chmod u+w ${file}/${filenametomodify} || fatal "${test}" "internal: chmod issue"
          truncate -s -1 ${file}/${filenametomodify} 2> $fd || fatal "${test}" "internal: truncate issue"
          printf "\x5f" >> ${file}/${filenametomodify} || echo fatal "${test}" "internal: printf issue"
        fi
        
        run_rawcooked -y $options "${file}"

        # check expected result
        if [ "${want}" == "fail" ] ; then
            if check_failure "file rejected at input" "file accepted at input" ; then
                 echo "OK: ${test}, file rejected at input" >&${fd}
            fi
            continue
        else
            if check_success "file rejected at input" "file accepted at input" ; then
               echo "OK: ${test}, file accepted at input" >&${fd}
           fi
        fi

        clean
    popd >/dev/null 2>&1
done < "${script_path}/paddingbits.txt"
# the option about the padding bits is requested only if the reversibility data is written
test="paddingbits"
pushd "${files_path}" >/dev/null 2>&1
    mkdir "${test}_dpx" "${test}_tiff" || fatal "internal" "mkdir command failed"
    ffmpeg -nostdin -f lavfi -i testsrc=size=64x48:rate=24 -frames:v 2 -pix_fmt gbrp10be "${test}_dpx/%03d.dpx" >/dev/null 2>&1 || fatal "internal" "ffmpeg command failed"
    for name in 001 002 ; do
        cp "Formats/TIFF/Flavors/Raw_Y_12_U/flower-minisblack-12.tif" "${test}_tiff/${name}.tif" || fatal "internal" "cp command failed"
    done
    for file in "${test}_dpx" "${test}_tiff" ; do
        for option in --info --conch --no-encode "--no-encode --hash" "--no-encode --check" "--encode --info" ; do
            run_rawcooked -y ${option} "${file}"
            if check_success "rejected with ${option}" "accepted with ${option}" && contains "padding bits" "${cmd_stdout}${cmd_stderr}" ; then
                echo "NOK: ${test}/${file}, padding option requested with ${option}: ${cmd_stderr}" >&${fd}
                status=1
            fi
        done
        for option in --no-check "--no-check -d" "--no-check --info --encode" "--no-check --conch --encode" ; do
            run_rawcooked -y ${option} "${file}"
            if check_failure "rejected with ${option}" "accepted with ${option}" && ! contains "Error: data may contain non-zero padding bits" "${cmd_stderr}" ; then
                echo "NOK: ${test}/${file}, padding option not requested with ${option}: ${cmd_stderr}" >&${fd}
                status=1
            fi
        done
        run_rawcooked -y --check "${file}"
        if check_success "encoding failed with --check" "encoded with --check" && ! contains "Info: data can contain non-zero padding bits" "${cmd_stderr}" ; then
            echo "NOK: ${test}/${file}, no information about the padding bits with --check: ${cmd_stderr}" >&${fd}
            status=1
        fi
    done
    clean
popd >/dev/null 2>&1

exit ${status}

