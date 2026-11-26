#!/bin/bash
blenderlatesturl=$(curl -s  https://www.blender.org/download/ |grep "Download Blender for Linux" | head -n 1 | grep -Eo 'https://www\.blender\.org/download/Blender([0-9]\.)([0-9]){1,3}(\.)?([0-9]){1,3}?/blender-([0-9]\.)([0-9]){1,3}(\.)?([0-9]){1,3}?-linux64.tar.xz/')
echo $blenderlatesturl
blenderlatesttar=$(echo $blenderlatesturl | grep -Eo 'blender-([0-9]\.)([0-9]){1,3}(\.)?([0-9]){1,3}?-linux64.tar.xz')
curl -s $blenderlatesturl -o $blenderlatesttar
