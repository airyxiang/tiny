#!/bin/bash
#用于恢复回收站中的文件，传入的参数是list.sh列出的编号，回复前需要确认交互，当原路径存在相同文件的时候，可以跳过或者加上时间戳以保留两个目录。

recyclebin="${HOME}/.recyclebin"
subindex="$recyclebin""/."'subindex'

lsbin() {
    # 调用同目录下的lsbin.sh脚本实现显示回收站中的文件列表，可以被其他脚本调用
    $(dirname $0)/lsbin.sh
}

tline=$(awk "NR==$1" $subindex)

if [ -z "$tline" ]; then
    echo record not found
    exit
else
    realpath=$(echo $tline | awk '{print $5}')
    stamp=$(echo $tline | awk '{print $1}')
    read -p "recover $realpath? (y/n[n])" choice
    if [ "$choice" != "y" ]; then
        echo canceled
        exit
    fi
fi

binpath=$recyclebin"/."$stamp"/*/*"

if [ -d $realpath ]; then
    if [ "ls -A $realpath" != "" ]; then
        read -p "$realpath is not empty, keep both/skip? (y/n[n])" choice
        if [ "$choice" == "y" ]; then
            mv -i $binpath $realpath"_"$stamp
            echo recover $realpath"_"$stamp
        else
            echo skipped
            exit
        fi
    else
        mv $binpath $realpath
        echo recover $realpath
    fi
elif [ -f $realpath ]; then
    read -p "$realpath exits, replace/keep both/skip? (r/k/s[s])" choice
    if [ "$choice" == "r" ]; then
        mv $binpath $realpath
    elif [ "$choice" == "k" ]; then
        mv -i $binpath $realpath"_"$stamp
        echo recover $realpath"_"$stamp
    else
        echo skipped
        exit
    fi
else
    mv $binpath $realpath
    echo recover $realpath
fi

DIRECTORY=$(dirname $binpath)
if [ "$(ls -A $DIRECTORY)" = "" ]; then
    rm -rf $recyclebin"/."$stamp
    sed -i '' "/$stamp/d" $subindex
    lsbin
fi
