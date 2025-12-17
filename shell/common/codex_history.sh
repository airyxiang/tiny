awk -F'"' '
{
    for(i=1;i<=NF;i++){
        if($i=="session_id") sid=$(i+2)
        if($i=="text")       txt=$(i+2)
    }
}
!seen[sid]++ {                # 确保同一 session_id 只打印一次
    if(length(txt)>100) txt = substr(txt,1,100) "…"
    printf "%s\t%s\n", sid, txt
}
' ~/.codex/history.jsonl