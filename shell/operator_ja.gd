# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Japanese copy for the field, battle reports and operator console.
const TEXT := {
	"Ratings unavailable": "このリリースでは評価を行いません",
	"Rank War  /  Operator": "ランク戦  /  オペレーター",
	"Operator link ready": "オペレーター接続完了",
	"Reported area": "報告地点",
	"Report · %d o'clock": "通信・%d時方向",
	"Guide point": "案内地点",
	"Guide · %d o'clock": "案内・%d時方向",
	"Only members who need the selected report will receive it.": "選んだ情報を必要な隊員だけに共有します。",
	"Report relayed.": "必要な隊員に共有しました。",
	"No one needs this report now.": "現在この情報が必要な隊員はいません。",
	"Draw inside the map.": "マップの範囲内で矢印を引いてください。",
	"Direction shared with %s.": "%sに方向を伝えました。",
	"Drag a contact": "敵をドラッグ",
	"To an ally: warn them. To the ground: expect it there": "味方へ：警告。地面へ：敵の行き先を予測",
	"Drag an ally or Everyone": "味方・全員をドラッグ",
	"To the ground: go there. To an ally: cover them": "地面へ：移動。味方へ：援護",
	"An arrow for the squad, or the ally it starts on": "部隊全員へ矢印。味方から引くとその隊員へ",
	"Your captain's rally. It comes before your orders": "隊長の集合地点。オペレーターの指示より優先",
	"More orders": "その他の指示",
	"Warn": "警告",
	"Go here": "ここへ移動",
	"Same order": "同じ指示",
	"It may go here": "敵の行き先を予測",
	"All but Snipers": "狙撃手以外",
	"Squad told where to expect it.": "敵の行き先の予測を部隊に伝えました。",
	"in danger": "自衛中",
	"captain's rally first": "隊長の集合を優先",
	"Expected": "敵の予測地点",
	"Expected · %d o'clock": "予測・%d時方向",
	"Move": "移動",
	"In sight or marked": "目視・マーク",
	"On radar, or a trace of Trion": "レーダー・トリオン反応",
	"Lost. A Bagworm hides its wearer from radar.": "ロスト。バッグワーム着用者はレーダーに映らない",
	"%d in sight  ·  %d detected  ·  %d lost": "目視 %d　・　反応 %d　・　ロスト %d",
	"%d of %d rivals found": "敵 %d / %d 人を発見",
	"A rival nobody has found": "未発見の敵",
	"Hover": "カーソルを合わせる",
	"Look closer": "詳細を見る",
	"Click an ally": "味方をクリック",
	"Focus on them": "選択する",
	"Everyone": "全員",
	"Scan": "精密走査",
	"Vision on": "視覚 ON",
	"Vision off": "視覚 OFF",
	"Cancel order": "指示を取り消す",
	"Point at a contact.": "敵の反応にカーソルを合わせてください。",
	"Report received": "通信を受信",
	"Already facing it": "すでにその方向を向いている",
	"In a fight": "交戦中",
	"Already informed": "共有済み",
	"Nobody in sight": "敵の姿なし",
	"Rivals close by": "複数の敵が接近",
	"Shielded": "シールドで防御",
	"Hit a rival": "敵に命中",
	"Hit from the %s": "%sから被弾",
	"Release to share  ·  Esc to cancel": "離すと共有　・　Escで中止",
	"Guide  ·  %s  ·  4 s": "方向案内　・　%s　・　4秒間",
    "Insufficient trion": "トリオン不足",
    "Damage %.2f → %.2f   ·   Settles at %.2f": "損失 %.2f → %.2f　残量予測 %.2f",
    "left arm": "左腕",
    "right arm": "右腕",
    "both arms": "両腕",
    "left leg": "左脚",
    "right leg": "右脚",
    "both legs": "両脚",
    "Lost %s": "%s欠損",
    " and ": "・",
    "Trion leak": "漏出中",
    "%s spotted": "%sを確認",
    "Rifle": "銃",
    "Blade": "ブレード",
    "Sight": "目視",
    "Last seen": "最終確認",
    "Shot": "射撃",
    "Mark": "マーク",
    "Activity": "トリオン反応",
    "Radar": "レーダー",
    "Stable": "異常なし",
    "View only": "観戦専用",
    "Operator profile": "オペレーター能力",
    "Menu": "メニュー",
    "■  Traversed passage": "■  通過済み",
    "Drag to move  ·  Right-click to cancel": "ドラッグで移動　・　右クリックで取り消し",
    "Drag to add a stop": "ドラッグで経由地を追加",
    "Drag an order's flag": "指示の旗をドラッグ",
    "Move the order. Right-click it to cancel": "行き先を変更。右クリックで取り消し",
    "Drag its line": "指示の線をドラッグ",
    "Add a stop": "経由地を追加",
    "Channel clear": "通信なし",
    "Whole squad": "部隊全員",
    "Request radar scan": "精密走査を要請",
    "Night vision on": "暗視支援 ON",
    "Night vision off": "暗視支援 OFF",
    "Dark area": "暗所",
    "Uses trion while active.": "使用中はトリオンを少しずつ消費します。",
    "Water optics on": "水中視覚支援 ON",
    "Water optics off": "水中視覚支援 OFF",
    "Improve underwater visibility for this dive.": "浮上するまで水中での視界を補助します。",
    "Select a diver.": "潜水中の隊員を選択してください。",
    "Use underwater visual support.": "水中視覚支援を使用してください。",
    "The selected agent's radar is off.": "選択した隊員のレーダーは停止中です。",
    "Lit area": "明所",
    "High gain": "光量過多",
    "Underwater": "水中",
    "No Operator link.": "オペレーターと通信できません。",
    "Select a living ally.": "戦闘中の味方を選択してください。",
    "Setting unchanged.": "設定は変わっていません。",
    "Daylight.": "昼間は暗視支援を使えません。",
    "Bailed out": "ベイルアウト",
    "%02d:%02d remaining": "残り %02d:%02d",
    "No agent": "空き",
    "Visual confirmed": "目視確認",
    "Turned %s": "%sを向いた",
    "Seat %d, %s": "隊員%d：%s",
    "unavailable": "選択不可",
    "Seat unavailable": "選択不可",
    "Seat %d is unavailable.": "隊員%dは選択できません。",
    "unknown observer": "確認者不明",
    "Seat %d": "隊員%d",
    "%s has bailed out": "%sはベイルアウト済み",
    "%s needs this report": "%sに共有が必要",
    "%s need this report": "%sに共有が必要",
    "%s has no report yet": "%sは未受信",
    "%s is already informed": "%sに共有済み",
    "No priority relay": "優先報告なし",
    "Squad already informed": "部隊全員に共有済み",
    "No living recipients": "送信できる隊員なし",
    "%s   ·   %s   ·   %ds ago": "%s　・　%s　・　%d秒前",
    "Report sent to %s.": "%sに情報を共有しました。",
    "Order sent to %s.": "%sに指示を出しました。",
    "the squad": "部隊全員",
    "Focused scan requested.": "精密走査を要請しました。",
    "Order cancelled.": "指示を取り消しました。",
    "Cover ally": "味方を援護",
    "Investigate": "偵察",
    "Avoid": "回避",
    "Regroup here": "ここに集合",
    "Withdraw here": "ここに退避",
    "Assessment updated.": "識別情報を更新しました。",
    "Professional total  %d": "能力合計　%d",
    "Provisional · %s": "暫定：%s",
    "The professional total excludes Trion.": "能力合計にトリオンは含みません。",
    "Possible Sniper": "狙撃手の可能性",
    "Possible Attacker": "攻撃手の可能性",
    "Rifle spotted": "銃を確認",
    "Blade spotted": "ブレードを確認",
    "Unknown squad": "所属不明",
    "Agent %d": "隊員%d",
    "No squad link.": "部隊と通信できません。",
    "Contact expired.": "反応をロストしました。",
    "No living recipient.": "送信できる隊員がいません。",
    "Clear assessment": "識別を解除",
    "That assessment needs a sighting.": "この識別には目視情報が必要です。",
    "No eligible recipient.": "指示を受けられる隊員がいません。",
    "No active order.": "有効な指示はありません。",
    "Select a living radar operator.": "戦闘中のレーダー担当を選んでください。",
    "Scan unavailable. Check trion or the active scan.": "走査できません。トリオン残量と走査状況を確認してください。",
    "Visual contact": "敵を目視",
    "Starmaker signal": "スタアメーカーの反応",
    "Trion activity": "トリオン反応",
    "Possible firing lane": "射線の可能性",
    "HIGH · seen above %s": "目視・HIGH（%sより上）",
    "LOW · seen below %s": "目視・LOW（%sより下）",
    "FLAT · seen level with %s": "目視・FLAT（%sと同じ高さ）",
    "Radar contact": "レーダー反応",
    "Regroup": "集合",
    "Withdraw": "退避",
    "Avoid contact": "敵を回避",
    "Order": "指示",
    "Issued": "送信済み",
    "Active": "行動中",
    "Acknowledged": "了解",
    "Completed": "完了",
    "Cancelled": "取消",
    "Unable": "実行不可",
    "Route blocked. Unable to follow.": "経路がふさがって進めません。",
    "Cover target unavailable.": "援護対象がいません。",
    "Recipient bailed out.": "対象の隊員はベイルアウトしました。",
    "Unable to comply.": "指示を実行できません。",
    "Correction. ": "訂正。",
    "Assessment cleared.": "識別を解除。",
    "east": "東",
    "southeast": "南東",
    "south": "南",
    "southwest": "南西",
    "west": "西",
    "northwest": "北西",
    "north": "北",
    "northeast": "北東",
    "central": "中央",
    "nearby": "付近",
    # Frozen field_ja.gd's desk-map landmarks; operator_charts.res was baked in English, so the park arrives numbered.
    "Bridge": "橋",
    "Central mall": "ショッピングモール",
    "Hall A": "Aホール",
    "Hall B": "Bホール",
    "School": "学校",
    "Tank yard": "タンクヤード",
    "Outcrop": "岩場",
    "Park 1": "公園1",
    "Last %s": "前回：%s",
    "%s %ds": "%s %d秒前",
    "Identify": "識別",
    "Seen by %s": "目視：%s",
    "Last seen by %s": "最終目視：%s",
    "%s from %s": "%s：%s",
    "Last %s from %s": "最終%s：%s",
    "Expired": "期限切れ",
}

static func _place(direction: String) -> String:
    if direction.ends_with(" sector"):
        return str(TEXT.get(direction.trim_suffix(" sector"),direction))+"地区"
    return TEXT.get(direction,direction)

static func radio_caption(ops, event: Dictionary) -> String:
    var recipient: int = event.get("recipient",-1)
    var who: String = ops.agent_name(recipient,event.get("team",-1)) if recipient>=0 else ""
    var address := who+"、" if recipient>=0 else ""
    match event.kind:
        "warning":
            var age := roundi(maxf(0,event.time-event.observed_at))
            var last := "（最終確認：%d秒前）"%age if event.source=="last_seen" and age>=1 else ""
            var band:String=ops.altitude_label(event,recipient)
            if not band.is_empty(): band="　"+band
            return address+_place(event.direction)+"に"+ops.contact_label(event)+"。"+band+last
        "assessment","correction":
            var prefix := "訂正。" if event.kind=="correction" else ""
            if event.assessment=="": return prefix+"識別を解除。"
            if event.assessment=="identity":
                return prefix+"反応は"+ops.agent_name(event.assessed_agent,event.team)+"と判明。"
            return prefix+_place(ops._sector(event.pos))+"、"+ops.contact_label(event)+"。"
        "scan":
            return who+"、レーダーを精密走査中。"
        "visual_support":
            if event.get("underwater",false):
                return who+("、水中の視覚支援オン。" if event.enabled else "、水中の視覚支援オフ。")
            return who+("、暗視支援オン。" if event.enabled else "、暗視支援オフ。")
        "order","order_status":
            if event.recipient==ops.ALL_BUT_SNIPERS: address = "狙撃手以外、"
            var action: String = {"move":"移動","regroup":"集合","withdraw":"退避","avoid":"敵を回避","cover":"援護","investigate":"偵察"}.get(event.get("order_kind",""),"指示")
            var ally: int = event.get("ally_id",-1)
            if event.kind=="order":
                if event.order_kind=="cover" and ally>=0: action=ops.agent_name(ally,event.team)+"を援護"
                return ops.order_sender(event)+"： "+address+_place(ops._sector(event.pos))+("へ" if event.order_kind=="move" else "で")+action+"。"
            match event.status:
                "acknowledged": return address+"了解。"
                "completed":
                    if event.order_kind=="cover" and ally>=0: return address+ops.agent_name(ally,event.team)+"の援護位置に到着。"
                    var report: String = {"move":"指定地点に到着","regroup":"集合地点に到着","withdraw":"退避地点に到着","avoid":"指定区域外へ退避","investigate":"捜索区域に到着"}.get(event.order_kind,"指示を完了")
                    return address+report+"。"
                "unable":
                    var reason: String = {"route_blocked":"経路がふさがって進めません","ally_unavailable":"援護対象がいません","recipient_unavailable":"隊員はベイルアウトしました","no_order":"有効な指示がありません","no_recipient":"対象の隊員がいません"}.get(event.get("reason",""),"指示を実行できません")
                    return address+reason+"。"
            return address+action+"："+str(TEXT.get(str(event.status).capitalize(),event.status))+"。"
    return ""
