# Use only with the matching Tools/energy.sh workload. Never learn new limits from the run.
# Usage: awk -f Tools/check-energy.awk build/energy.txt
BEGIN {
    split("paused dock wall both full", names, " ")
    cpu["paused"]=0.5; cpu["dock"]=5; cpu["wall"]=20; cpu["both"]=24; cpu["full"]=27
    wakes["paused"]=50; wakes["dock"]=200; wakes["wall"]=470; wakes["both"]=620; wakes["full"]=630
}
function median(a,b,c, t) {
    if (a > b) { t=a; a=b; b=t }
    if (b > c) b=c
    return (a > b ? a : b)
}
$1 ~ /^model=/ { model++; if ($0 != "model=Mac17,9 os=27.3.1") unknown=1 }
$1 ~ /^screen=/ { screen++; if ($0 != "screen=(1512.0, 982.0) @2.0x 外接电源 seconds=8") unknown=1 }
$1 ~ /^thermal=/ { thermal++; if ($0 != "thermal=0 fps=24 displays=1") unknown=1 }
/Invalid measurement/ { bad=1 }
$1 in cpu {
    mode=$1
    if (NF != 5 || $5 < 3) bad=1
    for (i=2;i<=5;i++) if ($i !~ /^[0-9]+([.][0-9]+)?$/) bad=1
    if ((mode=="paused" || mode=="dock") ? $4!=0 : ($4<19 || $4>25)) bad=1
    n=++count[mode]
    c[mode,n]=$2+0
    w[mode,n]=$3+0
}
END {
    for (i=1;i<=5;i++) if (count[names[i]]!=3) bad=1
    if (bad || unknown || model!=1 || screen!=1 || thermal!=1) {
        print "未判定。设备或负载与预算档案不符，或采样不完整。"
        exit 2
    }
    for (i=1;i<=5;i++) {
        m=names[i]
        load=median(c[m,1],c[m,2],c[m,3])
        rate=median(w[m,1],w[m,2],w[m,3])
        over=(load>cpu[m] || rate>wakes[m])
        printf "%-7s CPU %.2f / %.2f %%   wakes/s %.2f / %.2f   %s\n", m, load, cpu[m], rate, wakes[m], (over?"超限，需复测":"预算内")
        if (over) failed=1
    }
    exit failed+0
}
