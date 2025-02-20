#!/bin/bash
#清空回收站，支持单个清空或者全部清空，清空前需要确认交互。参数同样是编号或者-all

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

lsbin() {
    $(dirname $0)/lsbin.sh
}

if [ "$1" == '-all' ]; then
    read -p "clear resyclebin? (y/n[n])" choice
    if [ "$choice" == "y" ]; then
        while read line; do
            stamp=$(echo $line | awk '{print $1}')
            rm -rf $recyclebin"/."$stamp
            sed -i '' "/$stamp/d" $subindex
        done <$subindex
        lsbin
    else
        echo cancled
    fi
    exit
fi

tline=$(awk "NR==$1" $subindex)

if [ -z "$tline" ]; then
    echo record not found
    exit
fi

realpath=$(echo $tline | awk '{print $5}')
read -p "delete $realpath from bin? (y/n[n])" choice
if [ "$choice" == "y" ]; then
    stamp=$(echo $tline | awk '{print $1}')
    rm -rf $recyclebin"/."$stamp
    sed -i '' "/$stamp/d" $subindex
    lsbin
    exit
else
    echo cancled
    exit
fi
