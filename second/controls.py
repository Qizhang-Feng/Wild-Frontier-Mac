"""Extend the local activity with keyboard input and an audio-event adapter."""
from pathlib import Path

def apply(app: Path):
    folder=app/'smali/kr/co/cozysoft/wf2'
    name='Lkr/co/cozysoft/wf2/MacKeys;'
    player='Lkr/co/cozysoft/onion/Player;'
    screen='Lkr/co/cozysoft/onion/drivers/screen;'
    # Android keycodes. Use native directional events plus one spare finger for the HUD.
    # Coordinates refer to the 1280x720 game canvas and scale with the virtual display.
    buttons=[
     ('W',19),('S',20),('A',21),('D',22),
     ('J Space',(1202,648)), ('K 1',(802,651)), ('U 2',(918,603)), ('L 3',(1028,547)),
     ('I 4',(1126,456)), ('O 5',(1196,352)), ('P 6',(1221,245)),
     ('Q 0',(654,651)), ('M',(91,113)), ('X Backspace',(1220,50)),
     ('Enter',(640,647)), ('F',(640,475)), ('V',(90,171))]
    special={'Space':62,'Backspace':67,'Enter':66}
    def code(key):
     if key in special:return special[key]
     if key.isdigit():return 7+int(key)
     return 29+ord(key)-ord('A')
    bindings={code(k):i for i,(keys,pos) in enumerate(buttons) for k in keys.split()}
    assert len(bindings)==sum(len(keys.split())for keys,_ in buttons)
    cases='\n'.join('        0x%x -> :action%d'%(k,i)for k,i in sorted(bindings.items()))
    labels='\n'.join('    :action%d\n    const/16 v0, %d\n    goto :mapped'%(i,i)for i in range(len(buttons)))
    touchcases='\n'.join('        :touch%d'%i for i in range(4,len(buttons)))
    touchlabels='\n'.join('    :touch%d\n    const/16 v2, %d\n    const/16 v3, %d\n    goto :send'%(i,pos[0],pos[1])for i,(_,pos)in enumerate(buttons) if i>=4)
    smali=""".class final Lkr/co/cozysoft/wf2/MacKeys;
.super Ljava/lang/Object;

.field private static held:[Z
.field private static counts:[I
.field private static finger:I

.method static constructor <clinit>()V
    .locals 1
    const/16 v0, 0x80
    new-array v0, v0, [Z
    sput-object v0, @keys->held:[Z
    const/16 v0, @length
    new-array v0, v0, [I
    sput-object v0, @keys->counts:[I
    const/4 v0, -0x1
    sput v0, @keys->finger:I
    return-void
.end method

.method static key(IZ)Z
    .locals 5
    sparse-switch p0, :map
    const/4 v0, 0x0
    return v0
@labels
    :mapped
    sget-object v1, @keys->held:[Z
    aget-boolean v2, v1, p0
    if-eq v2, p1, :done
    aput-boolean p1, v1, p0
    sget-object v1, @keys->counts:[I
    aget v2, v1, v0
    if-eqz p1, :release
    add-int/lit8 v2, v2, 0x1
    aput v2, v1, v0
    const/4 v3, 0x1
    if-ne v2, v3, :done
    goto :dispatch
    :release
    add-int/lit8 v2, v2, -0x1
    aput v2, v1, v0
    if-nez v2, :done
    :dispatch
    const/4 v2, 0x4
    if-ge v0, v2, :touch
    add-int/lit8 v0, v0, 0x13
    if-eqz p1, :direction_up
    invoke-static {v0}, @player->NativeKeyDown(I)I
    goto :done
    :direction_up
    invoke-static {v0}, @player->NativeKeyUp(I)I
    goto :done
    :touch
    sget v2, @keys->finger:I
    const/4 v3, 0x2
    if-eqz p1, :lift
    if-ltz v2, :press
    invoke-static {v2, v3}, @keys->touch(II)V
    :press
    sput v0, @keys->finger:I
    const/4 v3, 0x0
    invoke-static {v0, v3}, @keys->touch(II)V
    goto :done
    :lift
    if-ne v0, v2, :done
    invoke-static {v0, v3}, @keys->touch(II)V
    const/4 v2, -0x1
    sput v2, @keys->finger:I
    :done
    const/4 v0, 0x1
    return v0
    :map
    .sparse-switch
@cases
    .end sparse-switch
.end method

.method private static touch(II)V
    .locals 5
    packed-switch p0, :coords
    return-void
@touchlabels
    :send
    invoke-static {}, @screen->getWidth()I
    move-result v0
    if-lez v0, :end
    mul-int/2addr v2, v0
    div-int/lit16 v2, v2, 0x500
    invoke-static {}, @screen->getHeight()I
    move-result v0
    if-lez v0, :end
    mul-int/2addr v3, v0
    div-int/lit16 v3, v3, 0x2d0
    const/4 v0, 0x1
    invoke-static {v0, p1, v2, v3}, @player->NativeTouchEvent(IIII)V
    :end
    return-void
    :coords
    .packed-switch 0x4
@touchcases
    .end packed-switch
.end method

.method static releaseAll()V
    .locals 4
    sget-object v0, @keys->held:[Z
    array-length v1, v0
    const/4 v3, 0x0
    :loop
    add-int/lit8 v1, v1, -0x1
    if-ltz v1, :end
    aget-boolean v2, v0, v1
    if-eqz v2, :loop
    invoke-static {v1, v3}, @keys->key(IZ)Z
    goto :loop
    :end
    return-void
.end method
"""
    for token,repl in dict(keys=name,player=player,screen=screen,length=str(len(buttons)),cases=cases,labels=labels,touchcases=touchcases,touchlabels=touchlabels).items():
     smali=smali.replace('@'+token,repl)
    assert '@' not in smali
    (folder/'MacKeys.smali').write_text(smali)
    activity=folder/'Main.smali'
    s=activity.read_text()
    for method,value in (('onKeyDown',1),('onKeyUp',0)):
     start=s.index('.method public '+method+'(')
     at=s.index('    .prologue',start)+len('    .prologue')
     s=s[:at]+f"""
const/4 v0, {value}
invoke-static {{p1, v0}}, {name}->key(IZ)Z
move-result v0
if-eqz v0, :original
return v0
:original
"""+s[at:]
    s+='''

.method public onWindowFocusChanged(Z)V
    .locals 0
    if-nez p1, :pass
    invoke-static {}, Lkr/co/cozysoft/wf2/MacKeys;->releaseAll()V
    :pass
    invoke-super {p0, p1}, Landroid/app/Activity;->onWindowFocusChanged(Z)V
    return-void
.end method
'''
    activity.write_text(s)

    path=app/'smali/kr/co/cozysoft/onion/drivers/vibrator.smali'
    s=path.read_text()
    marker='    sput v1, Lkr/co/cozysoft/onion/drivers/vibrator;->value:I'
    assert s.count(marker)==1
    s=s.replace(marker,'''    const/16 v2, 0x500
    if-lt v1, v2, :normal_feedback
    const/16 v2, 0x57f
    if-gt v1, v2, :normal_feedback
    add-int/lit16 v1, v1, -0x500
    invoke-static {v1}, Ljava/lang/Integer;->toString(I)Ljava/lang/String;
    move-result-object v1
    const-string v2, "WF2Sound"
    invoke-static {v2, v1}, Landroid/util/Log;->i(Ljava/lang/String;Ljava/lang/String;)I
    const/4 v1, -0x1
    :normal_feedback
'''+marker)
    marker='    invoke-static {}, Lkr/co/cozysoft/onion/Player;->getInstance()Lkr/co/cozysoft/onion/Player;'
    assert s.count(marker)==1
    s=s.replace(marker,'''    sget v1, Lkr/co/cozysoft/onion/drivers/vibrator;->value:I
    if-gez v1, :normal_play
    goto :sound_done
    :normal_play
'''+marker)
    s=s.replace('    .line 48\n','    :sound_done\n    .line 48\n')
    path.write_text(s)
