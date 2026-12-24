# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const TERMS: String = "squad-seat-v1"

var _directory: WeakRef
var d:
	get:
		return _directory.get_ref()
var ui:
	get:
		return d.ui
var menu:
	get:
		return d.session.menu

var _own_rid: String = ""
var _draft_squad: String = ""
var _recipient: String = ""
var _role: String = "field"
var _selected_offer: String = ""

# A confirmation refers to the member and revision that were on screen when
# it was opened, not to whichever squad happens to be selected on submit.
var _confirmation: Dictionary = {}
var _return_page: String = "squads"


func _init(directory) -> void:
	_directory = weakref(directory)


func reset() -> void:
	_own_rid = ""
	_draft_squad = ""
	_recipient = ""
	_role = "field"
	_selected_offer = ""
	_confirmation.clear()
	_return_page = "squads"


func _t(en: String, ja: String) -> String:
	return ja if ui.language == "ja" else en

func _account() -> String:
	return str(d.session.account_id)


func _body_rect() -> Rect2:
	return Rect2(72,150,1136,506)


func _button(node_name: String, caption: String, box: Rect2, callback: Callable) -> Button:
	var b: Button = ui._button(caption, box, callback)
	b.name = node_name
	b.clip_text = true
	b.tooltip_text = caption
	b.accessibility_name = caption
	return b


func _label(caption: String, box: Rect2) -> Label:
	var label: Label = Label.new()
	label.text = caption
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = caption
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 17)
	ui._place(label, box)
	return label


func _paragraph(rows: Container, caption: String) -> void:
	var label: Label = Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 17)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rows.add_child(label)


func _line(node_name: String, caption: String, box: Rect2) -> LineEdit:
	var line: LineEdit = LineEdit.new()
	line.name = node_name
	line.placeholder_text = caption
	line.accessibility_name = caption
	line.tooltip_text = caption
	line.add_theme_font_size_override("font_size", 17)
	line.expand_to_text_length = false
	ui._place(line, box)
	return line


func _option(picker: OptionButton, caption: String, value: String, selected: bool) -> void:
	var index: int = picker.item_count
	picker.add_item(caption)
	picker.set_item_metadata(index, value)
	if selected:
		picker.select(index)


func _member(squad: Dictionary, rid: String) -> Dictionary:
	for m: Dictionary in squad.get("members", []):
		if str(m.get("recruit_id", "")) == rid:
			return m
	return {}


func _squad(sid: String) -> Dictionary:
	for s: Dictionary in d.data.get("squads", []):
		if str(s.get("id", "")) == sid:
			return s
	return {}


func _can_invite(squad: Dictionary) -> bool:
	var captain: Dictionary = _member(squad, str(squad.get("captain_recruit_id", "")))
	return bool(squad.get("can_manage", false)) and captain.get("account_id") == _account()


func _parts() -> PackedStringArray:
	var parts: PackedStringArray = _recipient.strip_edges().split("/", true)
	if parts.size() != 2 or parts[0].is_empty() or parts[0].length() > 64 or parts[1].length() != 32:
		return PackedStringArray()
	for c: String in parts[0]:
		if not "abcdefghijklmnopqrstuvwxyz0123456789-".contains(c):
			return PackedStringArray()
	for c: String in parts[1]:
		if not "0123456789abcdef".contains(c):
			return PackedStringArray()
	return parts


func _can_send() -> bool:
	var squad: Dictionary = d.active()
	var parts: PackedStringArray = _parts()
	return (not _draft_squad.is_empty() and str(squad.get("id", "")) == _draft_squad
		and _can_invite(squad) and parts.size() == 2 and parts[0] != _account())


func _edited(value: String, send: Button) -> void:
	_recipient = value
	send.disabled = not _can_send()


func _picked_role(index: int, picker: OptionButton) -> void:
	_role = str(picker.get_item_metadata(index))


func _picked_own(index: int, picker: OptionButton, reference: LineEdit) -> void:
	_own_rid = str(picker.get_item_metadata(index))
	picker.tooltip_text = d.caption_of(picker, index)
	reference.text = _account() + "/" + _own_rid
	reference.caret_column = 0


func _copy_own() -> void:
	# Only put references from the authenticated player's roster on the clipboard.
	for card: Dictionary in d.data.get("recruits", []):
		if str(card.get("id", card.get("recruit_id", ""))) == _own_rid and not _own_rid.is_empty():
			DisplayServer.clipboard_set(_account() + "/" + _own_rid)
			return


func _send_invite(sid: String) -> void:
	if d.page != "consent" or sid != _draft_squad or not _can_send():
		return
	var parts: PackedStringArray = _parts()
	d.post("/v1/squads/%s/invitations" % sid.uri_encode(), {
		"request_id": d.request_id(), "account_id": parts[0],
		"recruit_id": parts[1], "role": _role
	}, "RecipientReference")


func _refresh() -> void:
	_selected_offer = ""
	d.refresh("consent", "Refresh")


func _role_text(value: String) -> String:
	match value:
		"field":
			return _t("Field agent", "戦闘員")
		"operator":
			return _t("Operator", "オペレーター")
		_:
			return value


func _status(value: String) -> String:
	match value:
		"pending":
			return _t("Pending", "保留中")
		"accepted":
			return _t("Accepted", "承諾済み")
		"declined":
			return _t("Declined", "辞退済み")
		"revoked":
			return _t("Revoked", "取消済み")
		"expired":
			return _t("Expired", "期限切れ")
		"unavailable":
			return _t("Unavailable", "利用不可")
		_:
			return value


func _offers() -> Array[Dictionary]:
	var offers: Array[Dictionary] = []
	for incoming: bool in [true, false]:
		var side: String = "Incoming" if incoming else "Outgoing"
		for seat: Dictionary in d.data.get("incoming" if incoming else "outgoing", []):
			var iid: String = str(seat.get("id", ""))
			if iid.is_empty() or (incoming and seat.get("account_id") != _account()):
				continue
			offers.append({"key": side + iid, "transfer": false, "incoming": incoming, "record": seat})
		for transfer: Dictionary in d.data.get("transfers", []):
			var tid: String = str(transfer.get("id", ""))
			var party: String = "to_account_id" if incoming else "from_account_id"
			if tid.is_empty() or transfer.get(party) != _account():
				continue
			offers.append({"key": side + "Transfer" + tid, "transfer": true, "incoming": incoming, "record": transfer})
	return offers


func _select_offer(key: String) -> void:
	_selected_offer = key
	d.show("consent", key)


func _offer_squad(record: Dictionary) -> String:
	var sid: String = str(record.get("squad_id", ""))
	var visible_squad: Dictionary = _squad(sid)
	if not visible_squad.is_empty():
		return str(d.squad_name(visible_squad))
	if record.has("branch_name") and record.has("captain_last_name"):
		var snapshot := record.duplicate()
		snapshot.members = [{"recruit_id":record.captain_recruit_id,"last_name":record.captain_last_name,
			"generated_last_name":record.get("captain_generated_last_name","")}]
		return d.squad_name(snapshot)
	for interval: Dictionary in d.data.get("history",[]):
		if interval.squad_id == sid:
			return _t("Squad %d","部隊 %d")%int(interval.number)
	return _t("Squad","部隊")


func _person(names: Dictionary, record: Dictionary, account_key: String, recruit_key: String) -> String:
	var rid: String = str(record.get(recruit_key, ""))
	var label: String = str(names.get(rid, ""))
	if not label.is_empty():
		return label
	return "%s/%s" % [str(record.get(account_key, "")), rid]


func _known_terms(record: Dictionary) -> bool:
	return record.get("terms_id") == TERMS and d.data.get("terms_id") == TERMS


func _describe(rows: Container, offer: Dictionary, names: Dictionary) -> void:
	var record: Dictionary = offer.record
	var incoming: bool = offer.incoming
	var transfer: bool = offer.transfer
	var direction: String = _t("Received", "受信") if incoming else _t("Sent", "送信")
	var subject: String = _t("Captaincy offer", "隊長交代の提案") if transfer else _t("Seat invitation", "入隊の招待")
	_paragraph(rows, "%s · %s · %s" % [direction, subject, _offer_squad(record)])
	if transfer:
		var previous: String = _person(names, record, "from_account_id", "from_recruit_id")
		var target: String = _person(names, record, "to_account_id", "to_recruit_id")
		_paragraph(rows, _t("Captain: %s → %s", "隊長：%s → %s") % [previous, target])
	else:
		var target: String = _person(names, record, "account_id", "recruit_id")
		_paragraph(rows, "%s · %s" % [target, _role_text(str(record.get("role", "")))])
	var expires: String = Time.get_datetime_string_from_unix_time(int(record.get("expires_at", 0)), true)
	_paragraph(rows, "%s · %s UTC" % [_status(str(record.get("status", ""))), _t("Expires %s", "有効期限 %s") % expires])
	if transfer:
		if bool(record.get("depart", false)):
			_paragraph(rows, _t("The current captain leaves when accepted.", "承諾すると現隊長は脱退します。"))
		else:
			_paragraph(rows, _t("The current captain stays as a member.", "現隊長は隊員として残ります。"))
	elif _known_terms(record):
		_paragraph(rows, _t("The contributing Branch keeps this recruit. The member can leave, and the captain can release them. Squad membership history is kept after departure.",
			"隊員の所属支部は変わりません。\n本人は脱退でき、隊長は除隊を決定できます。\n脱退後も部隊の所属履歴は残ります。"))
	else:
		_paragraph(rows, _t("These terms require a newer client.", "この条件には新しいクライアントが必要です。"))


func _answer(action: String, shown: Dictionary) -> void:
	if d.page != "consent" or shown.is_empty() or shown.key != _selected_offer:
		return
	for offer: Dictionary in _offers():
		if offer.key != shown.key:
			continue
		var record: Dictionary = offer.record
		if record != shown.record or record.get("status") != "pending":
			break
		var body: Dictionary = {}
		match action:
			"accept", "decline":
				if not offer.incoming:
					return
				if action == "accept" and not offer.transfer:
					if not _known_terms(record):
						return
					body["terms_id"] = TERMS
			"revoke":
				if offer.incoming:
					return
			_:
				return
		var resource: String = "transfers" if offer.transfer else "invitations"
		d.post("/v1/%s/%s/%s" % [resource, str(record.id).uri_encode(), action], body, _selected_offer)
		return
	d.notice = _t("This offer has changed. Refresh and review it again.", "提案が変更されました。更新して内容を確認してください。")
	d.show("consent", "Refresh")


func draw(focus: String) -> void:
	if d.page == "handoff" or d.page == "departure":
		_draw_confirmation(focus)
		return
	_confirmation.clear()
	d.frame("consent", _t("Invitations & captaincy", "招待・隊長交代"), "")
	var box: Rect2 = _body_rect()
	var gap: float = 16.0
	var left: float = floorf((box.size.x - gap) * 0.47)
	var x: float = box.position.x
	var y: float = box.position.y
	var right_x: float = x + left + gap
	var right: float = box.end.x - right_x
	var footer: float = box.end.y - 36.0
	var names: Dictionary = d.labels()
	var squad: Dictionary = d.active()
	var sid: String = str(squad.get("id", ""))
	if _draft_squad != sid:
		_draft_squad = sid
		_recipient = ""
		_role = "field"

	_label(_t("Your recruit reference · account/recruit_id", "自分の隊員の参照先 · アカウントID/隊員ID"), Rect2(x, y, left, 24))
	var own: OptionButton = d.picker("ReferenceRecruit", _t("Your recruit", "自分の隊員"), Rect2(x, y + 26, left, 32))
	own.clip_text = true
	var own_index: int = 0
	for card: Dictionary in d.data.get("recruits", []):
		var rid: String = str(card.get("id", card.get("recruit_id", "")))
		if rid.is_empty():
			continue
		if rid == _own_rid:
			own_index = own.item_count
		d.item(own, str(names.get(rid, rid)), rid, false, true)
	var copy_width: float = minf(82.0, left * 0.24)
	var reference: LineEdit = _line("OwnReference", _t("account/recruit_id", "アカウントID/隊員ID"), Rect2(x, y + 63, left - copy_width - 4, 32))
	reference.editable = false
	var copy: Button = _button("CopyReference", _t("Copy", "コピー"), Rect2(x + left - copy_width, y + 63, copy_width, 32), _copy_own)
	if own.item_count == 0:
		_own_rid = ""
		own.add_item(_t("No recruits", "隊員なし"))
		own.disabled = true
		copy.disabled = true
	else:
		own.select(own_index)
		_picked_own(own_index, own, reference)
		own.item_selected.connect(_picked_own.bind(own, reference))

	var heading: Label = _label(_t("No squad selected", "部隊が選択されていません"), Rect2(x, y + 107, left, 24))
	if not squad.is_empty():
		var words: String = _t("Invite to %s", "%sに招待")
		heading.text = Names.fit(words, [d.squad_name(squad)], heading.get_theme_font("font"), 17, left)
		heading.tooltip_text = words % d.squad_name(squad)
	var recipient: LineEdit = _line("RecipientReference", _t("Recipient: account/recruit_id", "招待先：アカウントID/隊員ID"),
		Rect2(x, y + 134, left, 32))
	recipient.max_length = 97
	recipient.text = _recipient
	recipient.editable = _can_invite(squad)
	var role_width: float = floorf(left * 0.43)
	var roles: OptionButton = d.picker("InviteRole", _t("Seat role", "役割"), Rect2(x, y + 172, role_width, 34))
	roles.clip_text = true
	_option(roles, _role_text("field"), "field", _role == "field")
	_option(roles, _role_text("operator"), "operator", _role == "operator")
	roles.disabled = not recipient.editable
	roles.item_selected.connect(_picked_role.bind(roles))
	var send: Button = _button("SendInvitation", _t("Send invitation", "招待を送信"),
		Rect2(x + role_width + 4, y + 172, left - role_width - 4, 34), _send_invite.bind(sid))
	send.disabled = not _can_send()
	recipient.text_changed.connect(_edited.bind(send))
	if footer > y + 220:
		var help: Container = menu._list("ConsentNotes", Rect2(x, y + 214, left, footer - y - 220))
		if not str(d.notice).is_empty():
			_paragraph(help, str(d.notice))
		if recipient.editable:
			_paragraph(help, _t("Enter the reference shared by the other Branch. Sending an invitation does not assign the recruit.",
				"他支部から受け取った参照先を入力してください。\n招待を送信しただけでは配属されません。"))
		else:
			_paragraph(help, _t("Only a squad captain can send invitations. You do not need a squad to accept one.",
				"招待を送信できるのは隊長だけです。\n部隊に所属していなくても招待を承諾できます。"))

	var list_height: float = floorf((footer - y - 36) * 0.39)
	_label(_t("Invitations & captaincy offers", "招待・隊長交代の提案"), Rect2(right_x, y, right, 24))
	var list: Container = menu._list("ConsentOffers", Rect2(right_x, y + 26, right, list_height))
	var detail_y: float = y + 32 + list_height
	var detail: Container = menu._list("OfferTerms", Rect2(right_x, detail_y, right, footer - detail_y - 6))
	var offers: Array[Dictionary] = _offers()
	var choice: Dictionary = {}
	for offer: Dictionary in offers:
		if offer.key == _selected_offer:
			choice = offer
			break
	if choice.is_empty() and not offers.is_empty():
		choice = offers[0]
		for offer: Dictionary in offers:
			if offer.record.get("status") == "pending":
				choice = offer
				break
	_selected_offer = str(choice.get("key", ""))
	for offer: Dictionary in offers:
		var record: Dictionary = offer.record
		var side: String = _t("Incoming", "受信") if offer.incoming else _t("Outgoing", "送信")
		var subject: String = _t("Captain", "隊長") if offer.transfer else _role_text(str(record.get("role", "")))
		var target: String = _person(names, record, "to_account_id", "to_recruit_id") if offer.transfer else _person(names, record, "account_id", "recruit_id")
		var words: String = "%s · %s · %s · %s · %s" % [side, "%s", subject, "%s", _status(str(record.get("status", "")))]
		var named: Array = [_offer_squad(record), target]
		var row: Button = menu._row(list, str(offer.key), words % named, offer.key == _selected_offer, _select_offer.bind(str(offer.key)))
		row.text = Names.fit(words, named, ui.display_font, 17, right - 46)
	if choice.is_empty():
		_paragraph(list, _t("No invitations or captaincy offers.", "招待や隊長交代の提案はありません。"))
	else:
		_describe(detail, choice, names)

	var half: float = floorf((left - 6.0) * 0.5)
	_button("Back", _t("Back", "戻る"), Rect2(x, footer, half, 36), back)
	_button("Refresh", _t("Refresh", "更新"), Rect2(x + half + 6, footer, left - half - 6, 36), _refresh)
	var pending: bool = not choice.is_empty() and choice.record.get("status") == "pending"
	var incoming: bool = bool(choice.get("incoming", true))
	var transfer: bool = bool(choice.get("transfer", false))
	var snapshot: Dictionary = choice.duplicate(true)
	if incoming and not transfer and not choice.is_empty():
		right -= 116
		ui.report_button(d.session,Rect2(right_x+right+6,footer,110,36),
			[{"label":_offer_squad(choice.record),"reasons":["name"],"body":{"invitation":choice.record.id}}])
	var decision_width: float = floorf((right - 6.0) * 0.55)
	var accept: Button = _button("AcceptCaptaincy" if transfer else "AcceptSeat",
		_t("Accept captaincy", "隊長就任を承諾") if transfer else _t("Accept seat", "入隊を承諾"),
		Rect2(right_x, footer, decision_width, 36), _answer.bind("accept", snapshot))
	accept.visible = incoming
	accept.disabled = not incoming or not pending or (not transfer and not _known_terms(choice.get("record", {})))
	var decline: Button = _button("Decline", _t("Decline", "辞退"),
		Rect2(right_x + decision_width + 6, footer, right - decision_width - 6, 36), _answer.bind("decline", snapshot))
	decline.visible = incoming
	decline.disabled = not incoming or not pending
	var revoke: Button = _button("Revoke", _t("Revoke", "取り消す"), Rect2(right_x, footer, decision_width, 36), _answer.bind("revoke", snapshot))
	revoke.visible = not incoming
	revoke.disabled = incoming or not pending
	menu._focus(focus, _t("Back", "戻る"))


func _allowed(page: String, squad: Dictionary, rid: String) -> bool:
	var member: Dictionary = _member(squad, rid)
	if member.is_empty() or not squad.has("revision"):
		return false
	var is_captain: bool = rid == str(squad.get("captain_recruit_id", ""))
	if page == "handoff":
		return not is_captain and _can_invite(squad)
	return (page == "departure" and member.get("account_id") == _account()
		and (not is_captain or squad.get("members", []).size() == 1))


func _begin(page: String, rid: String) -> void:
	var squad: Dictionary = d.active()
	_return_page = "members" if d.page == "members" else "squads"
	if not _allowed(page, squad, rid):
		_confirmation.clear()
		d.notice = _t("This member is not eligible for that action.", "この隊員にはその操作を行えません。")
		d.show(_return_page)
		return
	var names: Dictionary = d.labels()
	_confirmation = {
		"page": page, "squad_id": str(squad.id), "revision": int(squad.revision),
		"rid": rid, "label": str(names.get(rid, rid)), "squad_name": str(d.squad_name(squad)),
		"last": squad.get("members", []).size() == 1
	}
	d.show(page, "Back")


func handoff(rid: String) -> void:
	_begin("handoff", rid)


func leave(rid: String) -> void:
	_begin("departure", rid)


func _still_current() -> bool:
	if _confirmation.is_empty() or d.page != _confirmation.page:
		return false
	var squad: Dictionary = d.active()
	return (not squad.is_empty() and str(squad.get("id", "")) == _confirmation.squad_id
		and int(squad.get("revision", -1)) == _confirmation.revision
		and _allowed(str(d.page), squad, str(_confirmation.rid)))


func _draw_confirmation(focus: String) -> void:
	var passing: bool = d.page == "handoff"
	var title: String = _t("Offer captaincy", "隊長交代を提案") if passing else _t("Leave squad", "部隊を脱退")
	d.frame(str(d.page), title, "")
	var box: Rect2 = _body_rect()
	var footer: float = box.end.y - 36
	# The page's left column, as on the invitations page: the frame draws its divider between the columns.
	var column: float = floorf((box.size.x - 16.0) * 0.47)
	var rows: Container = menu._list("ConfirmationDetails", Rect2(box.position, Vector2(column, box.size.y - 48)))
	var current: bool = _still_current()
	if not current:
		_paragraph(rows, _t("The squad has changed. Go back and review the current squad before starting again.",
			"部隊情報が変更されました。\n戻って現在の編成を確認し、もう一度操作してください。"))
	else:
		_paragraph(rows, "%s · %s" % [str(_confirmation.squad_name), _t("Revision %d", "改訂 %d") % int(_confirmation.revision)])
		if passing:
			_paragraph(rows, _t("Offer the captain seat to %s?", "%s に隊長交代を提案しますか？") % str(_confirmation.label))
			_paragraph(rows, _t("Offer captaincy: the current captain stays as a member if the offer is accepted.",
				"「隊長交代を提案」：承諾後も現隊長は隊員として残ります。"))
			_paragraph(rows, _t("Hand off and leave: the current captain leaves only if the recipient accepts.",
				"「交代して脱退」：相手が承諾した時点で現隊長は脱退します。"))
		else:
			_paragraph(rows, _t("Remove %s from this squad? The recruit stays with your Branch.",
				"%s をこの部隊から脱退させますか？　隊員の所属支部は変わりません。") % str(_confirmation.label))
			if _confirmation.last:
				_paragraph(rows, _t("This is the last member. The squad will close.", "最後の隊員のため、部隊は解散します。"))
	var width: float = floorf((box.size.x - 12) / 3.0)
	_button("Back", _t("Back", "戻る"), Rect2(box.position.x, footer, width, 36), back)
	var ok: Button = _button("OfferCaptaincy" if passing else "LeaveSquad", title,
		Rect2(box.position.x + width + 6, footer, width, 36), _confirm.bind(false))
	ok.disabled = not current
	if passing:
		var depart: Button = _button("HandoffAndLeave", _t("Hand off and leave", "交代して脱退"),
			Rect2(box.position.x + 2 * (width + 6), footer, width, 36), _confirm.bind(true))
		depart.disabled = not current
	menu._focus(focus, _t("Back", "戻る"))


func _confirm(depart: bool) -> void:
	if not _still_current():
		_draw_stale()
		return
	var passing: bool = _confirmation.page == "handoff"
	var fields: Dictionary = {"recruit_id": str(_confirmation.rid)}
	if passing:
		fields["depart"] = depart
	elif depart:
		return
	var destination: String = _return_page
	if not passing and _confirmation.last:
		destination = "squads"
	_confirmation.clear()
	_return_page = "squads"
	# manage binds the checked selection/revision synchronously. Change only
	# the refresh destination; do not reselect, reload, or rebase the write.
	d.page = destination
	d.manage("transfer" if passing else "leave", fields)


func _draw_stale() -> void:
	_confirmation.clear()
	d.notice = _t("The squad has changed. No request was sent.", "部隊情報が変更されたため送信しませんでした。")
	if d.page == "handoff" or d.page == "departure":
		d.show(str(d.page), "Back")


func back() -> void:
	var destination: String = _return_page if d.page == "handoff" or d.page == "departure" else "squads"
	_confirmation.clear()
	_return_page = "squads"
	d.show(destination)
