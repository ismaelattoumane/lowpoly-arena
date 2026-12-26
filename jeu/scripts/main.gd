extends Node3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
const WeaponDB = preload("res://scripts/weapons.gd")
const MapLoader = preload("res://scripts/map_loader.gd")
const ScopeOverlay = preload("res://scripts/scope_overlay.gd")
const AssetsLib = preload("res://scripts/assets.gd")
const UiTheme = preload("res://scripts/ui_theme.gd")
const MenuBackdrop = preload("res://scripts/menu_backdrop.gd")
const Hud = preload("res://scripts/hud.gd")
const RADAR_PIXELS := 72.0
const RADAR_RANGE := 30.0
const SfxScript = preload("res://scripts/sfx.gd")
const SaveData = preload("res://scripts/save_data.gd")
const QUALITY_NAMES := ["Bas", "Moyen", "Élevé"]
const FPS_LIMITS := [30, 60, 120, 144, 0]
const FPS_LIMIT_NAMES := ["30", "60", "120", "144", "Illimité"]
const PORT := 2456
const MAX_PLAYERS := 10
# À changer dès qu'un RPC ou une règle réseau change : un client et un serveur de versions
# différentes se refusent mutuellement la connexion (message clair côté client).
const GAME_VERSION := "1.9.0"
const REGISTER_TIMEOUT := 10.0   # un pair connecté qui ne s'inscrit pas est déconnecté
const CONNECT_TIMEOUT := 12.0
const WS_CONNECT_WINDOW := 95.0  # salon en ligne : un serveur endormi met ~1 min à se réveiller, on réessaie pendant ce temps
const DEFAULT_SERVER_NAME := "Low Poly Arena"
# Salon en ligne par défaut (serveur Render). Un fichier serveur_en_ligne.txt à côté du jeu a la priorité.
const DEFAULT_ONLINE_URL := "wss://lowpoly-arena-ihx8.onrender.com"
# Code d'invitation : IPv4 + port codés sur 10 caractères (sans I, O, 0, 1 pour éviter les confusions).
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const PHASE_NAMES := ["Échauffement", "Préparation", "En jeu", "Fin de manche", "Fin de match"]
const MAX_HEALTH := 100
const ROUNDS_TO_WIN := 5
const ROUND_TIME := 120.0
const FREEZE_TIME := 4.0
const START_FREEZE_OTHER := 3.0
const ROUND_END_TIME := 5.0
const MATCH_END_TIME := 10.0
const WARMUP_START_DELAY := 5.0
const WARMUP_RESPAWN_DELAY := 2.0
const RESPAWN_DELAY := 3.0
const TDM_KILL_LIMIT := 30
const TDM_TIME := 600.0
const GG_TIME := 900.0
const TEAM_NAMES := ["BLEU", "ORANGE"]
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.55, 0.15)]
const MODE_NAMES := ["Élimination", "Match à mort", "Course aux armes"]
const MODE_DESCS := [
	"Par équipes, sans réapparition. Premier à 5 manches gagnées.",
	"Par équipes, réapparition libre. Première équipe à 30 éliminations.",
	"Chaque élimination te donne une nouvelle arme. Le premier à finir les 5 armes gagne."
]

enum Phase { WARMUP, FREEZE, LIVE, ROUND_END, MATCH_END }
enum Mode { ELIMINATION, TDM, GUNGAME }

var players: Dictionary = {}
# peer_id -> { name, team, kills, deaths, alive, weapon, accent, hat, level }
var roster: Dictionary = {}
var game_started := false
var phase: int = Phase.WARMUP
var phase_time_left := -1.0
var team_scores: Array = [0, 0]
var round_number := 0
var last_result := -1
var match_winner_id := -1
var mode: int = Mode.ELIMINATION
var map_id := ""
var map_info: Dictionary = {}
var map_spawns: Dictionary = {}
var map_list: Array = []   # cartes détectées (menu)
var map_preview: TextureRect
var ui_theme: Theme
var hud: RefCounted
var backdrop: RefCounted
var pages: Dictionary = {}
var nav_buttons: Array = []
var swatches: Array = []
var stat_values: Dictionary = {}
var map_root: Node3D
var state_sync_timer := 0.0
var scoreboard_refresh := 0.0
var last_shot_time: Dictionary = {}
var last_shot_seq: Dictionary = {}
var seq_hits_used: Dictionary = {}
var ready_peers: Array = []
var sfx: Node
var settings: Dictionary = {}
var profile: Dictionary = {}
var stats: Dictionary = {}
var sun_light: DirectionalLight3D
var pause_layer: CanvasLayer
var settings_layer: CanvasLayer
var pause_open := false
var settings_open := false
var ping_ms := -1
var ping_timer := 0.0
var last_tick_second := -1
var last_message_color := Color.WHITE

var menu_layer: CanvasLayer
var hud_layer: CanvasLayer
var status_label: Label
var address_input: LineEdit
var name_input: LineEdit
var map_select: OptionButton
var mode_select: OptionButton
var map_desc_label: Label
var mode_desc_label: Label
var weapon_select: OptionButton
var weapon_desc_label: Label
var accent_select: OptionButton
var hat_select: OptionButton
var hat_files: Array = [""]   # "" = aucun couvre-chef, puis les noms de fichiers de assets/hats
var scoreboard_panel: PanelContainer
var scoreboard_content: HBoxContainer
var last_health := 100
var net_version := GAME_VERSION   # variable (et non constante) pour pouvoir tester un désaccord de version
var dedicated := false            # vrai = serveur dédié : pas de joueur local, pas de HUD
var server_name := DEFAULT_SERVER_NAME
var server_port := PORT
var map_rotation: Array = []      # cartes jouées à tour de rôle (serveur dédié)
var rotation_index := 0
var connect_error := ""
var connecting := false
var invite_code := ""             # code d'invitation de l'hôte ("" tant que la box n'a pas répondu)
var invite_note := ""             # explication affichée à l'hôte (succès ou problème)
var invite_failed := false
var upnp: UPNP                    # mappage de port ouvert sur la box (à fermer en quittant)
var upnp_thread: Thread
var pause_invite_label: Label
var pause_copy_button: Button
var connect_token := 0
var connect_ws_url := ""          # non vide = connexion WebSocket (TCP/443) vers un salon en ligne
var ws_deadline := 0              # fin (ms) des réessais de connexion WebSocket
var max_clients_cfg := MAX_PLAYERS
var online_url := ""              # salon en ligne connu (fichier serveur_en_ligne.txt)
var online_button: Button

func _ready() -> void:
	var saved := SaveData.load_all()
	settings = saved["settings"]
	profile = saved["profile"]
	stats = saved["stats"]
	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	_build_menu()
	_build_hud()
	_build_settings()
	_build_pause()
	_restore_profile()
	_apply_settings()
	_setup_network_auth()
	var opts := _parse_launch_options()
	if bool(opts.get("server", false)):
		_start_dedicated(opts)
	else:
		_show_menu()

# Charge la carte `id` (scène du projet ou carte ajoutée). Renvoie false si elle est introuvable.
func _load_map(id: String) -> bool:
	var info := MapLoader.find(id)
	var loaded := MapLoader.instantiate_map(info)
	if loaded == null:
		return false
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	map_root = loaded
	map_root.name = "Map"
	add_child(map_root)
	map_id = id
	map_info = info
	map_spawns = MapLoader.spawns_of(map_root)
	sun_light = null
	for light in map_root.find_children("*", "DirectionalLight3D", true, false):
		sun_light = light
		sun_light.shadow_enabled = int(settings.get("quality", 2)) > 0
		break
	return true

func _build_menu() -> void:
	ui_theme = UiTheme.build()
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	var ui := Control.new()
	ui.theme = ui_theme
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(ui)

	# voile sombre à gauche : le texte reste lisible sur le décor 3D
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color(0.015, 0.025, 0.04, 0.97), Color(0.015, 0.025, 0.04, 0.84), Color(0.015, 0.025, 0.04, 0.0)])
	var shade_texture := GradientTexture2D.new()
	shade_texture.gradient = gradient
	shade_texture.fill_from = Vector2(0, 0)
	shade_texture.fill_to = Vector2(1, 0)
	shade_texture.width = 256
	shade_texture.height = 4
	var shade := TextureRect.new()
	shade.texture = shade_texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.anchor_right = 0.68
	shade.offset_right = 0
	ui.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_top", 30)
	margin.add_theme_constant_override("margin_bottom", 22)
	margin.add_theme_constant_override("margin_right", 40)
	ui.add_child(margin)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(650, 0)
	left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_theme_constant_override("separation", 12)
	margin.add_child(left)

	# ---- titre
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 16)
	var logo := TextureRect.new()
	logo.texture = load("res://icon.svg")
	logo.custom_minimum_size = Vector2(70, 70)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title_row.add_child(logo)
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", -6)
	var title_line := HBoxContainer.new()
	title_line.add_theme_constant_override("separation", 14)
	for part in [["LOW POLY", Color.WHITE], ["ARENA", UiTheme.ACCENT]]:
		var word := Label.new()
		word.text = part[0]
		word.add_theme_font_size_override("font_size", 56)
		word.add_theme_color_override("font_color", part[1])
		if UiTheme.bold() != null:
			word.add_theme_font_override("font", UiTheme.bold())
		title_line.add_child(word)
	title_box.add_child(title_line)
	var subtitle := Label.new()
	subtitle.text = "F P S   M U L T I J O U E U R   P A R   É Q U I P E S"
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	title_box.add_child(subtitle)
	title_row.add_child(title_box)
	left.add_child(title_row)

	# ---- navigation
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 4)
	left.add_child(nav)
	var group := ButtonGroup.new()
	nav_buttons = []
	for entry in [["JOUER", "play"], ["PERSONNALISER", "custom"], ["PROFIL", "profile"]]:
		var tab := Button.new()
		tab.text = entry[0]
		tab.theme_type_variation = "NavButton"
		tab.toggle_mode = true
		tab.button_group = group
		tab.focus_mode = Control.FOCUS_NONE
		var key: String = entry[1]
		tab.pressed.connect(func():
			sfx.play("click", -6.0)
			_show_page(key))
		nav.add_child(tab)
		nav_buttons.append(tab)
	var nav_spacer := Control.new()
	nav_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(nav_spacer)
	var settings_tab := Button.new()
	settings_tab.text = "PARAMÈTRES"
	settings_tab.theme_type_variation = "NavButton"
	settings_tab.focus_mode = Control.FOCUS_NONE
	settings_tab.pressed.connect(func():
		sfx.play("click", -6.0)
		_open_settings())
	nav.add_child(settings_tab)
	var quit_tab := Button.new()
	quit_tab.text = "QUITTER"
	quit_tab.theme_type_variation = "NavButton"
	quit_tab.focus_mode = Control.FOCUS_NONE
	quit_tab.pressed.connect(func():
		_save_profile()
		_upnp_close()
		get_tree().quit())
	nav.add_child(quit_tab)

	# ---- pages
	var page_panel := PanelContainer.new()
	page_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(page_panel)
	var play_page := _build_play_page()
	var custom_page := _build_custom_page()
	var profile_page := _build_profile_page()
	pages = {"play": play_page, "custom": custom_page, "profile": profile_page}
	for page in pages.values():
		page_panel.add_child(page)
	_show_page("play")
	nav_buttons[0].button_pressed = true

	var bottom := HBoxContainer.new()
	status_label = Label.new()
	status_label.text = "Prêt."
	status_label.add_theme_color_override("font_color", UiTheme.WARNING)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(status_label)
	var hint := Label.new()
	hint.text = "Échap : pause   •   Tab : scores   •   C : glisser   •   R : recharger"
	hint.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	hint.add_theme_font_size_override("font_size", 15)
	bottom.add_child(hint)
	left.add_child(bottom)

func _show_page(key: String) -> void:
	for page_key in pages:
		pages[page_key].visible = page_key == key
	if key == "profile":
		_refresh_stats()

func _section_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", UiTheme.ACCENT)
	return label

func _field_row(caption: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size = Vector2(62, 0)
	label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row

func _build_play_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	name_input = LineEdit.new()
	name_input.text = "Joueur"
	name_input.max_length = 16
	page.add_child(_field_row("PSEUDO", name_input))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 22)
	page.add_child(columns)

	# ---- créer une partie
	var create := VBoxContainer.new()
	create.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create.add_theme_constant_override("separation", 6)
	create.add_child(_section_title("CRÉER UNE PARTIE"))
	map_list = MapLoader.list_maps()
	map_select = OptionButton.new()
	for info in map_list:
		map_select.add_item(String(info["name"]) + ("  (ajoutée)" if info["source"] == "mod" else ""))
	create.add_child(_field_row("CARTE", map_select))
	map_preview = TextureRect.new()
	map_preview.custom_minimum_size = Vector2(0, 108)
	map_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	create.add_child(map_preview)
	map_desc_label = _hint_label("")
	create.add_child(map_desc_label)
	map_select.item_selected.connect(func(i: int): _show_map_info(i))
	mode_select = OptionButton.new()
	for n in MODE_NAMES:
		mode_select.add_item(n)
	create.add_child(_field_row("MODE", mode_select))
	mode_desc_label = _hint_label(MODE_DESCS[0])
	create.add_child(mode_desc_label)
	mode_select.item_selected.connect(func(i: int): mode_desc_label.text = MODE_DESCS[i])
	var host_button := _make_button("CRÉER LA PARTIE", "PrimaryButton")
	host_button.pressed.connect(_host_game)
	create.add_child(host_button)
	columns.add_child(create)

	# ---- rejoindre
	var join := VBoxContainer.new()
	join.custom_minimum_size = Vector2(210, 0)
	join.add_theme_constant_override("separation", 6)
	join.add_child(_section_title("REJOINDRE"))
	var ip_label := Label.new()
	ip_label.text = "Code d'invitation, IP ou domaine"
	ip_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	join.add_child(ip_label)
	address_input = LineEdit.new()
	address_input.text = "127.0.0.1"
	address_input.placeholder_text = "ABCDE-FGHJK"
	join.add_child(address_input)
	var paste_button := _make_button("COLLER LE CODE")
	paste_button.pressed.connect(func(): address_input.text = DisplayServer.clipboard_get().strip_edges())
	join.add_child(paste_button)
	var join_button := _make_button("REJOINDRE", "PrimaryButton")
	join_button.pressed.connect(_join_game)
	join.add_child(join_button)
	online_url = _load_online_url()
	online_button = _make_button("SALON EN LIGNE", "PrimaryButton")
	online_button.pressed.connect(func(): _connect_to(online_url))
	online_button.visible = online_url != ""
	join.add_child(online_button)
	join.add_child(_hint_label("Code d'un ami, ou SALON EN LIGNE (serveur permanent, fonctionne aussi depuis l'école ou le travail). Même version obligatoire (v%s)." % GAME_VERSION))
	columns.add_child(join)
	return page

func _build_custom_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	page.add_child(_section_title("ARME PRINCIPALE"))
	weapon_select = OptionButton.new()
	for id in WeaponDB.PRIMARY_IDS:
		weapon_select.add_item(WeaponDB.DATA[id]["name"])
	page.add_child(weapon_select)
	weapon_desc_label = _hint_label(_weapon_stats_text(0))
	page.add_child(weapon_desc_label)
	weapon_select.item_selected.connect(func(i: int):
		weapon_desc_label.text = _weapon_stats_text(WeaponDB.PRIMARY_IDS[i])
		_update_backdrop_loadout())

	page.add_child(_section_title("COULEUR D'ACCENT (ARME, LUNETTES, CHAPEAU)"))
	accent_select = OptionButton.new()   # liste de référence ; non affichée, les pastilles la pilotent
	for n in WeaponDB.ACCENT_NAMES:
		accent_select.add_item(n)
	var swatch_row := HBoxContainer.new()
	swatch_row.add_theme_constant_override("separation", 10)
	swatches = []
	for i in range(WeaponDB.ACCENTS.size()):
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(38, 38)
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.tooltip_text = WeaponDB.ACCENT_NAMES[i]
		var index := i
		swatch.pressed.connect(func():
			sfx.play("click", -6.0)
			accent_select.select(index)
			_refresh_swatches()
			_update_backdrop_loadout())
		swatch_row.add_child(swatch)
		swatches.append(swatch)
	page.add_child(swatch_row)

	page.add_child(_section_title("COUVRE-CHEF"))
	hat_select = OptionButton.new()
	hat_select.add_item("Aucun")
	hat_files = [""]
	for file_name in AssetsLib.list_models("hats"):
		hat_files.append(file_name)
		hat_select.add_item(WeaponDB.hat_label(file_name))
	page.add_child(hat_select)
	hat_select.item_selected.connect(func(_i: int): _update_backdrop_loadout())
	page.add_child(_hint_label("L'aperçu à droite se met à jour en direct. Le pistolet reste toujours disponible (touche 2). En Course aux armes, l'arme dépend de ton niveau. Les chapeaux sont des modèles 3D du dossier assets/hats ou mods/hats."))
	return page

func _build_profile_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	page.add_child(_section_title("STATISTIQUES"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	stat_values = {}
	for entry in [["kills", "ÉLIMINATIONS"], ["deaths", "MORTS"], ["ratio", "RATIO K/D"], ["matches", "PARTIES"], ["wins", "VICTOIRES"], ["time", "TEMPS DE JEU"]]:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UiTheme.box(Color(0.02, 0.035, 0.055, 0.8), UiTheme.BORDER, 1, 8, 14))
		var inner := VBoxContainer.new()
		inner.add_theme_constant_override("separation", -4)
		var value := Label.new()
		value.add_theme_font_size_override("font_size", 40)
		value.add_theme_color_override("font_color", UiTheme.ACCENT)
		if UiTheme.bold() != null:
			value.add_theme_font_override("font", UiTheme.bold())
		inner.add_child(value)
		var caption := Label.new()
		caption.text = entry[1]
		caption.add_theme_font_size_override("font_size", 14)
		caption.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		inner.add_child(caption)
		card.add_child(inner)
		grid.add_child(card)
		stat_values[entry[0]] = value
	page.add_child(grid)
	page.add_child(_hint_label("Statistiques enregistrées sur cet ordinateur (parties avec manches ou limite de score uniquement, pas l'échauffement)."))
	var reset_button := _make_button("RÉINITIALISER LES STATISTIQUES", "DangerButton")
	reset_button.pressed.connect(func():
		stats = SaveData.DEFAULT_STATS.duplicate()
		_save_all()
		_refresh_stats())
	page.add_child(reset_button)
	return page

func _refresh_swatches() -> void:
	for i in range(swatches.size()):
		var selected := i == accent_select.selected
		var style := UiTheme.box(WeaponDB.ACCENTS[i], Color.WHITE if selected else Color(0, 0, 0, 0.55), 3 if selected else 1, 19, 0)
		for state in ["normal", "hover", "pressed", "focus"]:
			swatches[i].add_theme_stylebox_override(state, style)

func _update_backdrop_loadout() -> void:
	if backdrop != null and backdrop.is_active():
		backdrop.set_loadout(_custom_weapon(), _custom_accent(), _custom_hat())

func _small_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label

func _hint_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(160, 0)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	return label

func _weapon_stats_text(id: int) -> String:
	var w: Dictionary = WeaponDB.DATA[id]
	var dmg := "%d" % int(w["damage"])
	if int(w["pellets"]) > 1:
		dmg += " x%d" % int(w["pellets"])
	return "%s\nDégâts %s  |  %.1f tirs/s  |  Chargeur %d" % [w["desc"], dmg, 1.0 / float(w["delay"]), int(w["mag"])]

func _show_map_info(index: int) -> void:
	if index < 0 or index >= map_list.size():
		map_desc_label.text = "Aucune carte trouvée."
		map_preview.texture = null
		return
	map_desc_label.text = String(map_list[index]["description"])
	map_preview.texture = MapLoader.load_preview(map_list[index])
	if backdrop != null and backdrop.is_active():
		backdrop.show_map(map_list[index])

func _custom_weapon() -> int:
	return WeaponDB.PRIMARY_IDS[weapon_select.selected] if weapon_select != null and weapon_select.selected >= 0 else 0

func _custom_accent() -> int:
	return maxi(0, accent_select.selected) if accent_select != null else 0

func _custom_hat() -> String:
	if hat_select == null or hat_select.selected < 0 or hat_select.selected >= hat_files.size():
		return ""
	return String(hat_files[hat_select.selected])

func _make_button(caption: String, variation: String = "") -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 46)
	button.focus_mode = Control.FOCUS_NONE
	if variation != "":
		button.theme_type_variation = variation
	button.pressed.connect(func(): sfx.play("click", -6.0))
	return button

func _style_label(label: Label, font_size: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))

func _set_mouse_ignore(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_set_mouse_ignore(child)

func _build_hud() -> void:
	hud = Hud.new()
	hud.build(self, ui_theme)
	hud_layer = hud.layer
	scoreboard_panel = hud.scoreboard_panel
	scoreboard_content = hud.scoreboard_content

# ---------------------------------------------------------------- Connexion


# ---------------------------------------------------- Profil, paramètres, sauvegarde

func _restore_profile() -> void:
	name_input.text = String(profile["name"])
	address_input.text = String(profile["ip"])
	weapon_select.select(clampi(int(profile["weapon"]), 0, weapon_select.item_count - 1))
	accent_select.select(clampi(int(profile["accent"]), 0, accent_select.item_count - 1))
	hat_select.select(maxi(0, hat_files.find(String(profile["hat"]))))
	var saved_map := String(profile["map"])
	for i in range(map_list.size()):
		if map_list[i]["id"] == saved_map:
			map_select.select(i)
	mode_select.select(clampi(int(profile["mode"]), 0, mode_select.item_count - 1))
	_show_map_info(maxi(0, map_select.selected))
	mode_desc_label.text = MODE_DESCS[mode_select.selected]
	weapon_desc_label.text = _weapon_stats_text(WeaponDB.PRIMARY_IDS[weapon_select.selected])
	_refresh_swatches()
	_refresh_stats()

func _save_profile() -> void:
	profile = {
		"name": _local_name(), "ip": address_input.text.strip_edges(),
		"weapon": maxi(0, weapon_select.selected), "accent": _custom_accent(), "hat": _custom_hat(),
		"map": String(map_list[map_select.selected]["id"]) if map_select.selected >= 0 and map_select.selected < map_list.size() else "arena", "mode": maxi(0, mode_select.selected)
	}
	_save_all()

func _save_all() -> void:
	SaveData.save_all({"settings": settings, "profile": profile, "stats": stats})

func _refresh_stats() -> void:
	if stat_values.is_empty():
		return
	var kills := int(stats["kills"])
	var deaths := int(stats["deaths"])
	var minutes := int(float(stats["play_time"]) / 60.0)
	stat_values["kills"].text = str(kills)
	stat_values["deaths"].text = str(deaths)
	stat_values["ratio"].text = "%.2f" % (float(kills) / maxf(1.0, float(deaths)))
	stat_values["matches"].text = str(int(stats["matches"]))
	stat_values["wins"].text = str(int(stats["wins"]))
	stat_values["time"].text = "%dh%02d" % [minutes / 60, minutes % 60]

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_instance_valid(address_input):
		_save_profile()
		_upnp_close()

func _apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(float(settings["master"]), 0.0001)))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if bool(settings["fullscreen"]) else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(settings["vsync"]) else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(FPS_LIMITS[clampi(int(settings["max_fps"]), 0, FPS_LIMITS.size() - 1)])
	var quality := clampi(int(settings["quality"]), 0, 2)
	var viewport := get_viewport()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = [0.7, 0.85, 1.0][quality]
	viewport.msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	if is_instance_valid(sun_light):
		sun_light.shadow_enabled = quality > 0
	if hud != null:
		hud.fps_label.visible = bool(settings["show_fps"])
	_apply_settings_to_local_player()

func _apply_settings_to_local_player() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var id := multiplayer.get_unique_id()
	if players.has(id) and is_instance_valid(players[id]):
		var player = players[id]
		player.mouse_sensitivity = player.MOUSE_SENSITIVITY * float(settings["sensitivity"])
		player.base_fov = float(settings["fov"])

func _add_slider(parent: Control, caption: String, key: String, min_v: float, max_v: float, step: float, suffix: String, scale: float = 1.0) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = float(settings[key])
	slider.custom_minimum_size = Vector2(230, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(80, 0)
	value_label.text = "%s%s" % [str(snappedf(float(settings[key]) * scale, 0.01)), suffix]
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float):
		settings[key] = v
		value_label.text = "%s%s" % [str(snappedf(v * scale, 0.01)), suffix]
		_apply_settings())
	slider.drag_ended.connect(func(_changed: bool): sfx.play("shot_pistol", -8.0))
	parent.add_child(row)

func _add_check(parent: Control, caption: String, key: String) -> void:
	var check := CheckButton.new()
	check.text = caption
	check.button_pressed = bool(settings[key])
	check.focus_mode = Control.FOCUS_NONE
	check.toggled.connect(func(pressed: bool):
		settings[key] = pressed
		_apply_settings())
	parent.add_child(check)

func _add_option(parent: Control, caption: String, key: String, items: Array) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var option := OptionButton.new()
	for item in items:
		option.add_item(String(item))
	option.select(clampi(int(settings[key]), 0, items.size() - 1))
	option.custom_minimum_size = Vector2(230, 0)
	option.item_selected.connect(func(i: int):
		settings[key] = i
		_apply_settings())
	row.add_child(option)
	parent.add_child(row)

func _modal_panel(layer: CanvasLayer) -> VBoxContainer:
	var ui := Control.new()
	ui.theme = ui_theme
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	ui.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	ui.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size = Vector2(520, 0)
	panel.add_child(column)
	return column

func _build_settings() -> void:
	settings_layer = CanvasLayer.new()
	settings_layer.layer = 20
	settings_layer.visible = false
	add_child(settings_layer)
	var column := _modal_panel(settings_layer)
	var title := Label.new()
	title.text = "PARAMÈTRES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.35, 0.9, 0.88))
	column.add_child(title)
	_add_slider(column, "Volume général", "master", 0.0, 1.0, 0.05, " %", 100.0)
	_add_slider(column, "Sensibilité souris", "sensitivity", 0.3, 3.0, 0.05, " x")
	_add_slider(column, "Champ de vision", "fov", 70.0, 110.0, 1.0, "°")
	_add_option(column, "Qualité graphique", "quality", QUALITY_NAMES)
	_add_option(column, "Limite d'images/s", "max_fps", FPS_LIMIT_NAMES)
	_add_check(column, "Plein écran (F11)", "fullscreen")
	_add_check(column, "Synchronisation verticale", "vsync")
	_add_check(column, "Afficher FPS et ping", "show_fps")
	var back := _make_button("RETOUR")
	back.pressed.connect(_close_settings)
	column.add_child(back)

func _build_pause() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.layer = 10
	pause_layer.visible = false
	add_child(pause_layer)
	var column := _modal_panel(pause_layer)
	column.custom_minimum_size = Vector2(340, 0)
	var title := Label.new()
	title.text = "PAUSE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.35, 0.9, 0.88))
	column.add_child(title)
	column.add_child(_hint_label("La partie continue pendant la pause."))
	pause_invite_label = _hint_label("")
	column.add_child(pause_invite_label)
	pause_copy_button = _make_button("COPIER LE CODE D'INVITATION")
	pause_copy_button.pressed.connect(func(): DisplayServer.clipboard_set(invite_code))
	column.add_child(pause_copy_button)
	var resume := _make_button("REPRENDRE")
	resume.pressed.connect(func(): _set_pause(false))
	column.add_child(resume)
	var options := _make_button("PARAMÈTRES")
	options.pressed.connect(_open_settings)
	column.add_child(options)
	var to_menu := _make_button("RETOUR AU MENU")
	to_menu.pressed.connect(func():
		_set_pause(false)
		_return_to_menu("Partie quittée."))
	column.add_child(to_menu)
	var quit_button := _make_button("QUITTER LE JEU")
	quit_button.pressed.connect(func():
		_save_profile()
		_upnp_close()
		get_tree().quit())
	column.add_child(quit_button)

func _set_pause(open: bool) -> void:
	pause_open = open
	_refresh_invite_ui()
	pause_layer.visible = open
	_refresh_mouse_and_block()

func _open_settings() -> void:
	settings_open = true
	settings_layer.visible = true
	_refresh_mouse_and_block()

func _close_settings() -> void:
	settings_open = false
	settings_layer.visible = false
	_save_all()
	_refresh_mouse_and_block()

func _refresh_mouse_and_block() -> void:
	if game_started:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if (pause_open or settings_open) else Input.MOUSE_MODE_CAPTURED
	_update_ui_block()

func _update_ui_block() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var id := multiplayer.get_unique_id()
	if players.has(id) and is_instance_valid(players[id]):
		players[id].ui_blocking = pause_open or settings_open

# ---------------------------------------------------------------- Ping

@rpc("any_peer", "call_remote", "unreliable")
func ping_request(sent_ms: int) -> void:
	if multiplayer.is_server():
		rpc_id(multiplayer.get_remote_sender_id(), "ping_reply", sent_ms)

@rpc("authority", "call_remote", "unreliable")
func ping_reply(sent_ms: int) -> void:
	ping_ms = int(Time.get_ticks_msec() - sent_ms)

func _local_name() -> String:
	return name_input.text.strip_edges() if name_input != null else ""

# ------------------------- Jouer en ligne sans réglage : UPnP + code d'invitation

func _encode_invite(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	var value := 0
	for part in parts:
		value = (value << 8) | clampi(int(part), 0, 255)
	value = (value << 16) | clampi(port, 1, 65535)
	var out := ""
	for i in range(10):
		out = CODE_ALPHABET[value & 31] + out
		value >>= 5
	return out.substr(0, 5) + "-" + out.substr(5)

# Renvoie {"host", "port"} si `text` est un code d'invitation valide, sinon {}.
func _decode_invite(text: String) -> Dictionary:
	var t := text.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if t.length() != 10:
		return {}
	var value := 0
	for c in t:
		var idx := CODE_ALPHABET.find(c)
		if idx < 0:
			return {}
		value = (value << 5) | idx
	if (value >> 48) != 0:
		return {}
	var port := value & 0xFFFF
	var ip_int := (value >> 16) & 0xFFFFFFFF
	if port == 0:
		return {}
	return {"host": "%d.%d.%d.%d" % [(ip_int >> 24) & 255, (ip_int >> 16) & 255, (ip_int >> 8) & 255, ip_int & 255], "port": port}

# Adresse privée, locale ou « partagée » (CGNAT 100.64.0.0/10) : inutilisable depuis Internet.
func _is_unroutable_ip(ip: String) -> bool:
	var p := ip.split(".")
	if p.size() != 4:
		return true
	var a := int(p[0])
	var b := int(p[1])
	return a == 0 or a == 10 or a == 127 or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254) \
		or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168)

func _start_upnp() -> void:
	invite_code = ""
	invite_failed = false
	invite_note = "Ouverture automatique du port en cours..."
	_refresh_invite_ui()
	if upnp_thread != null:
		return
	upnp_thread = Thread.new()
	upnp_thread.start(_upnp_worker)

# Dans un thread : la découverte de la box bloque quelques secondes.
func _upnp_worker() -> void:
	var result := {"state": "", "ip": "", "upnp": null}
	var u := UPNP.new()
	var err := u.discover(2000, 2, "InternetGatewayDevice")
	if err != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		result["state"] = "no_gateway"
	else:
		var mapped := u.add_port_mapping(PORT, PORT, "Low Poly Arena", "UDP", 0)
		if mapped != UPNP.UPNP_RESULT_SUCCESS:
			mapped = u.add_port_mapping(PORT, PORT, "Low Poly Arena", "UDP", 86400)   # certaines box refusent le bail illimité
		if mapped != UPNP.UPNP_RESULT_SUCCESS:
			result["state"] = "refused"
		else:
			result["upnp"] = u
			result["ip"] = u.query_external_address()
			result["state"] = "ok"
	_upnp_done.call_deferred(result)

func _upnp_done(result: Dictionary) -> void:
	if upnp_thread != null:
		upnp_thread.wait_to_finish()
		upnp_thread = null
	var still_hosting := game_started and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not dedicated
	var u: UPNP = result.get("upnp")
	if not still_hosting:
		if u != null:
			u.delete_port_mapping(PORT, "UDP")   # l'hôte est déjà reparti au menu
		return
	upnp = u
	var ip := String(result.get("ip", ""))
	match String(result["state"]):
		"no_gateway":
			invite_failed = true
			invite_note = "Ta box n'a pas répondu (UPnP désactivé ?). Active l'UPnP dans sa configuration, ou joue via Tailscale (voir LISEZMOI)."
		"refused":
			invite_failed = true
			invite_note = "Ta box a refusé d'ouvrir le port UDP %d. Ouvre-le à la main, ou joue via Tailscale (voir LISEZMOI)." % PORT
		_:
			if ip == "" or _is_unroutable_ip(ip):
				invite_failed = true
				invite_note = "Ton accès Internet n'a pas d'adresse publique propre (%s, probablement partagée par ton fournisseur) : tes amis ne pourront pas te joindre. Joue via Tailscale (voir LISEZMOI)." % ip
			else:
				invite_code = _encode_invite(ip, PORT)
				invite_note = "Code copié dans le presse-papiers : envoie-le à tes amis."
				DisplayServer.clipboard_set(invite_code)
	_refresh_invite_ui()

func _upnp_close() -> void:
	if upnp != null:
		upnp.delete_port_mapping(PORT, "UDP")
		upnp = null
	invite_code = ""
	invite_note = ""
	invite_failed = false

func _refresh_invite_ui() -> void:
	if pause_invite_label == null:
		return
	var hosting := game_started and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not dedicated
	pause_invite_label.visible = hosting
	pause_copy_button.visible = hosting and invite_code != ""
	if hosting:
		pause_invite_label.text = ("Code d'invitation : %s\n%s" % [invite_code, invite_note]) if invite_code != "" else invite_note

func _exit_tree() -> void:
	if upnp_thread != null and upnp_thread.is_started():
		upnp_thread.wait_to_finish()

# ------------------------------- Réseau : version, serveur dédié, journal

# Journal du serveur dédié : sortie d'erreur (jamais mise en mémoire tampon, donc lisible en direct
# avec journalctl / tail) + fichier user://serveur.log (vidé à chaque démarrage).
var log_file: FileAccess

func _log(text: String) -> void:
	if not dedicated:
		return
	var line := "[%s] %s" % [Time.get_datetime_string_from_system(false, true), text]
	printerr(line)
	if log_file == null:
		log_file = FileAccess.open("user://serveur.log", FileAccess.WRITE)
	if log_file != null:
		log_file.store_line(line)
		log_file.flush()

# Échange de version AVANT toute communication de jeu (étape d'authentification de Godot) :
# évite les désynchronisations quand client et serveur n'ont pas le même jeu.
func _setup_network_auth() -> void:
	var sm := multiplayer as SceneMultiplayer
	if sm == null:
		return
	sm.auth_callback = _on_auth_data
	sm.auth_timeout = 6.0
	sm.peer_authenticating.connect(_on_peer_authenticating)
	sm.peer_authentication_failed.connect(_on_peer_auth_failed)
	multiplayer.peer_connected.connect(_on_peer_connected)

func _on_peer_authenticating(id: int) -> void:
	(multiplayer as SceneMultiplayer).send_auth(id, net_version.to_utf8_buffer())

func _on_auth_data(id: int, data: PackedByteArray) -> void:
	var sm := multiplayer as SceneMultiplayer
	var theirs := data.get_string_from_utf8()
	if theirs == net_version:
		sm.complete_auth(id)
		return
	if multiplayer.is_server():
		_log("Connexion refusée (pair %d) : version %s au lieu de %s" % [id, theirs, net_version])
		# Petit délai : le client doit avoir le temps de lire la version du serveur pour l'afficher.
		get_tree().create_timer(0.7).timeout.connect(func() -> void:
			if multiplayer.has_multiplayer_peer() and (multiplayer as SceneMultiplayer).get_authenticating_peers().has(id):
				(multiplayer as SceneMultiplayer).disconnect_peer(id))
	else:
		connect_error = "Version différente : ton jeu est en %s, le serveur en %s. Utilise la même version que le serveur." % [net_version, theirs]
		sm.disconnect_peer(id)

func _on_peer_auth_failed(id: int) -> void:
	if multiplayer.is_server():
		_log("Authentification non terminée pour le pair %d" % id)

func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	_log("Pair %d connecté (%d connecté(s))" % [id, multiplayer.get_peers().size()])
	if dedicated and multiplayer.get_peers().size() > max_clients_cfg:
		_log("Pair %d refusé : serveur plein" % id)
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	if dedicated:
		Engine.max_fps = 60
	get_tree().create_timer(REGISTER_TIMEOUT).timeout.connect(_kick_if_unregistered.bind(id))

# Sans joueur, le serveur n'a presque rien à faire : on ralentit sa boucle (hébergeurs à faible CPU).
func _adapt_server_rate() -> void:
	if dedicated:
		Engine.max_fps = 60 if not roster.is_empty() else 10

func _kick_if_unregistered(id: int) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and multiplayer.get_peers().has(id) and not roster.has(id):
		_log("Pair %d déconnecté : pas d'inscription après %d s" % [id, int(REGISTER_TIMEOUT)])
		multiplayer.multiplayer_peer.disconnect_peer(id)

# Options de lancement : --server --map=arena --rotation=arena,ruins --mode=tdm --port=2456 --max=10 --name="Mon serveur"
# (à écrire après « -- » avec le moteur : godot --headless -- --server ; avec l'exécutable exporté : LowPolyFPS --headless -- --server)
func _parse_launch_options() -> Dictionary:
	var opts := {}
	var known := ["server", "map", "rotation", "mode", "port", "max", "name", "transport"]
	var list: Array = []
	list.append_array(OS.get_cmdline_args())
	list.append_array(OS.get_cmdline_user_args())
	var i := 0
	while i < list.size():
		var arg := String(list[i])
		if arg.begins_with("--"):
			var body := arg.substr(2)
			var key := body
			var value := ""
			var has_value := false
			if body.contains("="):
				key = body.get_slice("=", 0)
				value = body.substr(key.length() + 1)
				has_value = true
			if known.has(key):
				if key == "server":
					opts[key] = true
				elif has_value:
					opts[key] = value
				elif i + 1 < list.size() and not String(list[i + 1]).begins_with("--"):
					opts[key] = String(list[i + 1])
					i += 1
		i += 1
	return opts

func _parse_mode(text: String) -> int:
	var t := text.to_lower().strip_edges()
	if t.is_valid_int():
		return clampi(int(t), 0, MODE_NAMES.size() - 1)
	match t:
		"tdm", "deathmatch", "matchamort":
			return Mode.TDM
		"gungame", "gg", "course":
			return Mode.GUNGAME
	return Mode.ELIMINATION

# Serveur dédié : héberge sans fenêtre utile et sans joueur local (le pair 1 n'est PAS un joueur).
func _start_dedicated(opts: Dictionary) -> void:
	dedicated = true
	Engine.physics_ticks_per_second = 30   # le serveur ne simule personne : il valide les tirs sur les dernières positions reçues
	Engine.max_fps = 60   # sans limite, un serveur sans écran tournerait à 100 % du processeur
	server_name = String(opts.get("name", DEFAULT_SERVER_NAME)).replace("_", " ").left(40)   # « _ » = espace (pas d'espace dans les options systemd)
	server_port = clampi(int(opts.get("port", PORT)), 1024, 65535)
	var max_clients := clampi(int(opts.get("max", MAX_PLAYERS)), 2, MAX_PLAYERS)
	max_clients_cfg = max_clients
	var transport := String(opts.get("transport", "enet")).to_lower()
	# Hébergeurs web (Render...) : le port à écouter est donné par la variable d'environnement PORT.
	if transport == "ws" and not opts.has("port") and OS.has_environment("PORT"):
		server_port = clampi(int(OS.get_environment("PORT")), 1024, 65535)
	mode = _parse_mode(String(opts.get("mode", "0")))
	map_rotation = []
	for part in String(opts.get("rotation", opts.get("map", "arena"))).split(",", false):
		map_rotation.append(part.strip_edges())
	if map_rotation.is_empty():
		map_rotation.append("arena")
	var peer: MultiplayerPeer
	var error: int
	if transport == "ws":
		var ws_peer := WebSocketMultiplayerPeer.new()
		error = ws_peer.create_server(server_port, "*")   # le TLS (wss://) est géré par l'hébergeur
		peer = ws_peer
	else:
		var enet_peer := ENetMultiplayerPeer.new()
		error = enet_peer.create_server(server_port, max_clients)
		peer = enet_peer
	if error != OK:
		printerr("Impossible de créer le serveur sur le port %d (erreur %d). Port déjà utilisé ?" % [server_port, error])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_match_state()
	rotation_index = 0
	if not _load_map(String(map_rotation[0])):
		printerr("Carte introuvable ou illisible : %s" % String(map_rotation[0]))
		get_tree().quit(1)
		return
	game_started = true
	menu_layer.visible = false
	hud_layer.visible = false
	_adapt_server_rate()
	_log("Serveur dédié « %s » prêt : %s port %d, %d joueurs max, mode %s, cartes %s, version %s" % [
		server_name, "WebSocket (TCP)" if transport == "ws" else "UDP", server_port, max_clients, MODE_NAMES[mode], ", ".join(PackedStringArray(map_rotation)), net_version])

# Entre deux matchs, passe à la carte suivante de la rotation et prévient les clients.
func _server_rotate_map() -> void:
	if map_rotation.size() < 2:
		return
	rotation_index = (rotation_index + 1) % map_rotation.size()
	var next := String(map_rotation[rotation_index])
	if next == map_id:
		return
	if not _load_map(next):
		_log("Rotation : carte « %s » illisible, on reste sur « %s »" % [next, map_id])
		return
	_log("Nouvelle carte : %s" % next)
	rpc("sync_match_config", next, mode)

func _host_game() -> void:
	connecting = false
	_save_profile()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, MAX_PLAYERS - 1)   # l'hôte occupe lui-même un emplacement
	if error != OK:
		status_label.text = "Erreur création serveur : %s" % error
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_match_state()
	mode = maxi(0, mode_select.selected) if mode_select != null else 0
	var chosen := String(map_list[map_select.selected]["id"]) if map_select != null and map_select.selected >= 0 and map_select.selected < map_list.size() else "arena"
	if not _load_map(chosen):
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		status_label.text = "Carte introuvable ou illisible : %s" % chosen
		return
	_server_add_player(1, _local_name(), _custom_weapon(), _custom_accent(), _custom_hat())
	_start_game()
	status_label.text = "Partie créée sur le port %d" % PORT
	_start_upnp()

func _join_game() -> void:
	_connect_to(address_input.text)

# Accepte : code d'invitation, IP, nom de domaine, « hôte:port », ou adresse d'un salon en ligne (wss://... ou *.onrender.com).
func _connect_to(raw: String) -> void:
	if connecting:
		return
	_save_profile()
	var text := raw.strip_edges()
	if text.is_empty():
		status_label.text = "Entre un code d'invitation, une adresse IP ou un nom de domaine."
		return
	connect_error = ""
	var ws_url := _ws_url_from(text)
	if ws_url != "":
		connect_ws_url = ws_url
		ws_deadline = Time.get_ticks_msec() + int(WS_CONNECT_WINDOW * 1000.0)
		connecting = true
		connect_token += 1
		status_label.text = "Connexion au salon en ligne..."
		_start_ws_attempt()
		if connecting:
			get_tree().create_timer(WS_CONNECT_WINDOW).timeout.connect(_on_connect_timeout.bind(connect_token))
		return
	connect_ws_url = ""
	# « hôte » ou « hôte:port » (nom de domaine ou IPv4), ou code d'invitation.
	var host := text
	var port := PORT
	var decoded := _decode_invite(text)
	if not decoded.is_empty():
		host = String(decoded["host"])
		port = int(decoded["port"])
	elif text.count(":") == 1:
		host = text.get_slice(":", 0).strip_edges()
		var port_text := text.get_slice(":", 1).strip_edges()
		if not port_text.is_valid_int() or int(port_text) < 1 or int(port_text) > 65535:
			status_label.text = "Port invalide : « %s »." % port_text
			return
		port = int(port_text)
	if host.is_empty():
		status_label.text = "Adresse invalide."
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(host, port)
	if error != OK:
		if error == ERR_CANT_RESOLVE:
			status_label.text = "Adresse introuvable : « %s ». Vérifie l'orthographe, ou ta connexion Internet." % host
		else:
			status_label.text = "Impossible de se connecter (erreur %d)." % error
		return
	multiplayer.multiplayer_peer = peer
	_connect_client_signals()
	connecting = true
	connect_token += 1
	status_label.text = "Connexion à %s:%d..." % [host, port]
	get_tree().create_timer(CONNECT_TIMEOUT).timeout.connect(_on_connect_timeout.bind(connect_token))

func _connect_client_signals() -> void:
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

# Salon en ligne : tout passe par une connexion sortante WebSocket (port 443 en wss://), comme un site web.
# Fonctionne donc depuis une école, un travail ou un réseau mobile où le UDP et les ports entrants sont bloqués.
func _ws_url_from(text: String) -> String:
	var t := text.strip_edges()
	var low := t.to_lower()
	if low.begins_with("wss://") or low.begins_with("ws://"):
		return t
	if low.begins_with("https://"):
		return "wss://" + t.substr(8).trim_suffix("/")
	if low.begins_with("http://"):
		return "ws://" + t.substr(7).trim_suffix("/")
	if low.ends_with(".onrender.com") or low.ends_with(".onrender.com/"):
		return "wss://" + t.trim_suffix("/")
	return ""

func _start_ws_attempt() -> void:
	var peer := WebSocketMultiplayerPeer.new()
	var tls: TLSOptions = TLSOptions.client() if connect_ws_url.to_lower().begins_with("wss://") else null
	var error := peer.create_client(connect_ws_url, tls)
	if error != OK:
		connecting = false
		status_label.text = "Adresse du salon en ligne invalide : %s" % connect_ws_url
		return
	multiplayer.multiplayer_peer = peer
	_connect_client_signals()

func _retry_ws(token: int) -> void:
	if connecting and token == connect_token:
		_start_ws_attempt()

func _load_online_url() -> String:
	for path in [OS.get_executable_path().get_base_dir().path_join("serveur_en_ligne.txt"), "user://serveur_en_ligne.txt"]:
		if FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null:
				var line := file.get_line().strip_edges()
				if line != "":
					return line
	return DEFAULT_ONLINE_URL

func _on_connect_timeout(token: int) -> void:
	if connecting and token == connect_token:
		ws_deadline = 0
		_on_connection_failed()

func _on_connected_to_server() -> void:
	connecting = false
	status_label.text = "Connecté au serveur !"
	_reset_match_state()
	_start_game()
	rpc_id(1, "register_player", _local_name(), _custom_weapon(), _custom_accent(), _custom_hat())

func _on_connection_failed() -> void:
	if not connecting:
		return
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	# Salon en ligne endormi (hébergeur gratuit) : on réessaie toutes les 4 s pendant ~1 min 30.
	if connect_ws_url != "" and connect_error == "" and Time.get_ticks_msec() < ws_deadline:
		status_label.text = "Réveil du salon en ligne en cours (jusqu'à 1 minute)..."
		get_tree().create_timer(4.0).timeout.connect(_retry_ws.bind(connect_token))
		return
	connecting = false
	if connect_error != "":
		status_label.text = connect_error
	elif connect_ws_url != "":
		status_label.text = "Salon en ligne injoignable. Vérifie l'adresse, ta connexion, et que le réseau (école, travail) ne bloque pas ce site."
	else:
		status_label.text = "Connexion impossible : serveur éteint ou plein, port UDP fermé, ou version différente du jeu (la tienne : %s)." % net_version

func _on_server_disconnected() -> void:
	# Refus pendant la connexion (version différente, serveur plein...) : message d'échec, pas « connexion perdue ».
	if connecting:
		_on_connection_failed()
		return
	_return_to_menu("Connexion au serveur perdue.")

func _on_peer_disconnected(peer_id: int) -> void:
	if multiplayer.is_server():
		if roster.has(peer_id):
			_log("%s est parti (%d joueur(s) restant(s))" % [String(roster[peer_id]["name"]), roster.size() - 1])
		roster.erase(peer_id)
		_adapt_server_rate()
		last_shot_time.erase(peer_id)
		last_shot_seq.erase(peer_id)
		seq_hits_used.erase(peer_id)
		ready_peers.erase(peer_id)
		rpc("remove_player", peer_id)
		_broadcast_roster()
		_server_check_round()
	else:
		_remove_player_local(peer_id)

func _return_to_menu(message: String) -> void:
	connecting = false
	_upnp_close()
	pause_open = false
	pause_layer.visible = false
	settings_open = false
	settings_layer.visible = false
	_save_all()
	_refresh_stats()
	for id in players.keys():
		if is_instance_valid(players[id]):
			players[id].queue_free()
	players.clear()
	roster.clear()
	ready_peers.clear()
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	map_id = ""
	map_info = {}
	map_spawns = {}
	hud.set_scope(false)
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	game_started = false
	_reset_match_state()
	_show_menu()
	status_label.text = message

func _reset_match_state() -> void:
	phase = Phase.WARMUP
	phase_time_left = -1.0
	team_scores = [0, 0]
	round_number = 0
	last_result = -1
	match_winner_id = -1
	last_health = 100

# ------------------------------------------------------- Joueurs (serveur)

func _team_counts() -> Array:
	var counts := [0, 0]
	for id in roster:
		counts[int(roster[id]["team"])] += 1
	return counts

func _sanitize_name(raw: String, id: int) -> String:
	var cleaned := raw.strip_edges().replace("\n", " ").left(16)
	return cleaned if cleaned != "" else "Joueur %d" % id

func _server_add_player(id: int, raw_name: String, weapon: int, accent: int, hat: String) -> void:
	if not multiplayer.is_server() or roster.has(id):
		return
	var counts := _team_counts()
	var team := 0 if counts[0] <= counts[1] else 1
	roster[id] = {
		"name": _sanitize_name(raw_name, id), "team": team, "kills": 0, "deaths": 0, "alive": true,
		"weapon": weapon if WeaponDB.PRIMARY_IDS.has(weapon) else 0,
		"accent": clampi(accent, 0, WeaponDB.ACCENTS.size() - 1),
		"hat": _sanitize_hat(hat),
		"level": 0
	}
	if id != 1:
		# Le nouveau joueur apprend d'abord la carte et le mode, puis les joueurs présents.
		rpc_id(id, "sync_match_config", map_id, mode)
		for existing in players.keys():
			var info := _spawn_for(int(existing))
			rpc_id(id, "spawn_player", int(existing), int(roster[existing]["team"]), info["pos"], info["yaw"], _primary_for(int(existing)))
	var spawn := _spawn_for(id)
	_log("%s rejoint l'équipe %s (%d joueur(s))" % [String(roster[id]["name"]), TEAM_NAMES[team], roster.size()])
	rpc("spawn_player", id, team, spawn["pos"], spawn["yaw"], _primary_for(id))
	_broadcast_roster()
	if id != 1:
		rpc_id(id, "sync_game_state", phase, phase_time_left, team_scores, round_number, last_result, match_winner_id)
	# Arrivée en pleine manche d'élimination : le joueur attend la manche suivante.
	if phase == Phase.LIVE and mode == Mode.ELIMINATION:
		_server_mark_dead(id)
	_server_check_round()

# Nom de fichier de chapeau : lettres minuscules, chiffres et _ uniquement (pas de chemin).
func _sanitize_hat(raw: String) -> String:
	var regex := RegEx.new()
	regex.compile("^[a-z0-9_]{1,32}$")
	return raw if regex.search(raw) != null else ""

func _primary_for(id: int) -> int:
	if not roster.has(id):
		return 0
	if mode == Mode.GUNGAME:
		var order: Array = WeaponDB.GUN_GAME_ORDER
		return int(order[mini(int(roster[id]["level"]), order.size() - 1)])
	return int(roster[id]["weapon"])

@rpc("authority", "call_remote", "reliable")
func sync_match_config(new_map: String, new_mode: int) -> void:
	mode = new_mode
	if not _load_map(new_map):
		_return_to_menu("Carte introuvable chez toi : « %s ». Ajoute-la dans le dossier mods/maps puis réessaie." % new_map)
		return
	_refresh_info()

func is_peer_ready(id: int) -> bool:
	return ready_peers.has(id)

# Un client se déclare prêt une fois son propre joueur créé : à partir de là
# le serveur peut lui envoyer les positions des autres joueurs.
@rpc("any_peer", "call_remote", "reliable")
func client_ready() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id != 0 and not ready_peers.has(id):
		ready_peers.append(id)

@rpc("any_peer", "call_remote", "reliable")
func register_player(raw_name: String, weapon: int, accent: int, hat: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		return
	_server_add_player(id, raw_name, weapon, accent, hat)

func _spawn_for(id: int) -> Dictionary:
	var team := int(roster[id]["team"]) if roster.has(id) else 0
	var members: Array = []
	for other in roster:
		if int(roster[other]["team"]) == team:
			members.append(int(other))
	members.sort()
	return MapLoader.spawn_for(map_spawns, team, maxi(0, members.find(id)), members.size())

func _broadcast_roster() -> void:
	rpc("sync_roster", roster)

@rpc("authority", "call_local", "reliable")
func sync_roster(data: Dictionary) -> void:
	roster = data
	_apply_roster_to_players()
	_refresh_info()

func _apply_roster_to_players() -> void:
	for id in players:
		if roster.has(id) and is_instance_valid(players[id]):
			players[id].set_display_name(String(roster[id]["name"]))
			players[id].apply_customization(int(roster[id]["accent"]), String(roster[id]["hat"]))

@rpc("authority", "call_local", "reliable")
func remove_player(peer_id: int) -> void:
	_remove_player_local(peer_id)

func _remove_player_local(peer_id: int) -> void:
	if players.has(peer_id):
		if is_instance_valid(players[peer_id]):
			players[peer_id].queue_free()
		players.erase(peer_id)
	_refresh_info()

@rpc("authority", "call_local", "reliable")
func spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float, primary: int) -> void:
	_spawn_player(peer_id, team, pos, yaw, primary)

func _spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float, primary: int) -> void:
	if players.has(peer_id):
		return
	var player := PLAYER_SCENE.instantiate()
	player.name = "Player_%d" % peer_id
	player.set_multiplayer_authority(peer_id)
	player.team = team
	player.primary = primary
	player.position = pos
	player.rotation.y = yaw
	add_child(player)
	players[peer_id] = player
	player.health_changed.connect(_on_health_changed.bind(peer_id))
	player.ammo_changed.connect(_on_ammo_changed.bind(peer_id))
	player.hit_confirmed.connect(_on_hit_confirmed)
	player.damaged.connect(_on_damaged.bind(peer_id))
	player.weapon_changed.connect(_on_weapon_changed.bind(peer_id))
	player.zoom_changed.connect(_on_zoom_changed.bind(peer_id))
	if peer_id == multiplayer.get_unique_id():
		if not multiplayer.is_server():
			rpc_id(1, "client_ready")
		hud.set_health(player.health, MAX_HEALTH)
		hud.set_ammo(player.ammo, player.reserve_ammo, int(player.wd()["mag"]))
		hud.set_weapon(String(player.wd()["name"]))
		player.set_input_enabled(true)
		_apply_settings_to_local_player()
		_update_ui_block()
	else:
		player.set_input_enabled(false)
	_apply_roster_to_players()
	_apply_phase_to_local_player()
	_refresh_info()

func _start_game() -> void:
	game_started = true
	if backdrop != null and backdrop.is_active():
		backdrop.stop()
	menu_layer.visible = false
	hud_layer.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if players.has(multiplayer.get_unique_id()):
		players[multiplayer.get_unique_id()].set_input_enabled(true)

func _show_menu() -> void:
	menu_layer.visible = true
	hud_layer.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if backdrop == null:
		backdrop = MenuBackdrop.new()
	if not backdrop.is_active() and not map_list.is_empty():
		backdrop.start(self, map_list[clampi(map_select.selected, 0, map_list.size() - 1)], _custom_weapon(), _custom_accent(), _custom_hat())

# ------------------------------------------- Dégâts et validation (serveur)

func server_process_hit(attacker_id: int, target_id: int, hit_point: Vector3, weapon_id: int, hits: int, seq: int) -> void:
	if not multiplayer.is_server():
		return
	if phase != Phase.WARMUP and phase != Phase.LIVE:
		return
	if attacker_id == target_id or not players.has(attacker_id) or not players.has(target_id):
		return
	if not roster.has(attacker_id) or not roster.has(target_id):
		return
	var attacker: Node = players[attacker_id]
	var target: Node = players[target_id]
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return
	if attacker.health <= 0 or target.health <= 0:
		return
	# Pas de tir ami.
	if int(roster[attacker_id]["team"]) == int(roster[target_id]["team"]):
		return
	# L'arme annoncée doit être celle que le joueur peut réellement avoir.
	if weapon_id < 0 or weapon_id >= WeaponDB.DATA.size():
		return
	if weapon_id != _primary_for(attacker_id) and weapon_id != WeaponDB.PISTOL:
		return
	var weapon: Dictionary = WeaponDB.DATA[weapon_id]
	hits = clampi(hits, 1, int(weapon["pellets"]))
	# Cadence maximale (un même tir peut toucher plusieurs cibles, dans la limite des plombs).
	var now := Time.get_ticks_msec() / 1000.0
	if int(last_shot_seq.get(attacker_id, -1)) != seq:
		if now - float(last_shot_time.get(attacker_id, -10.0)) < float(weapon["delay"]) * 0.7:
			return
		last_shot_time[attacker_id] = now
		last_shot_seq[attacker_id] = seq
		seq_hits_used[attacker_id] = 0
	if int(seq_hits_used.get(attacker_id, 0)) + hits > int(weapon["pellets"]):
		return
	# Le point d'impact annoncé doit être proche de la cible et à portée.
	var eye: Vector3 = attacker.global_position + Vector3(0.0, attacker.current_eye_height(), 0.0)
	var target_center: Vector3 = target.global_position + Vector3(0.0, 0.9, 0.0)
	if hit_point.distance_to(target_center) > 2.5 or eye.distance_to(hit_point) > 155.0:
		return
	# Ligne de vue : aucun décor entre le tireur et le point d'impact.
	var query := PhysicsRayQueryParameters3D.create(eye, hit_point)
	query.collision_mask = attacker.LAYER_WORLD
	var blocker: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not blocker.is_empty():
		var blocked_at: Vector3 = blocker["position"]
		if blocked_at.distance_to(eye) > 0.5 and blocked_at.distance_to(hit_point) > 0.5:
			return
	seq_hits_used[attacker_id] = int(seq_hits_used.get(attacker_id, 0)) + hits
	# Zone touchée : calculée par le serveur (tête x2, torse x1, jambes x0,75).
	var zone := _server_hit_zone(attacker, target, eye, hit_point)
	var amount := int(round(float(weapon["damage"]) * hits * float(WeaponDB.ZONE_MULT[zone])))
	_server_apply_damage(attacker_id, target_id, amount, weapon_id, zone)

func _server_hit_zone(attacker: Node, target: Node, eye: Vector3, hit_point: Vector3) -> int:
	# 1) Le serveur retire lui-même un rayon vers la cible : s'il touche une de ses boîtes de zone, elle fait foi.
	var direction := (hit_point - eye).normalized()
	var query := PhysicsRayQueryParameters3D.create(eye, hit_point + direction * 1.5)
	query.collision_mask = attacker.LAYER_HITBOX
	query.exclude = attacker.hitbox_rids()
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty() and result["collider"].has_meta("player") and result["collider"].get_meta("player") == target:
		return int(result["collider"].get_meta("zone"))
	# 2) Sinon (retard réseau), on prend la zone la plus proche du point annoncé, s'il reste proche de la cible.
	return target.zone_near(hit_point)

func _server_apply_damage(attacker_id: int, target_id: int, amount: int, weapon_id: int, zone: int) -> void:
	var target: Node = players[target_id]
	target.health = maxi(0, target.health - amount)
	target.rpc("receive_health", target.health, attacker_id)
	if target.health > 0:
		return
	var attacker_team := int(roster[attacker_id]["team"])
	roster[target_id]["alive"] = false
	roster[target_id]["deaths"] = int(roster[target_id]["deaths"]) + 1
	roster[attacker_id]["kills"] = int(roster[attacker_id]["kills"]) + 1
	target.rpc("receive_death", attacker_id)
	rpc("announce_kill", attacker_id, target_id, weapon_id, zone == WeaponDB.ZONE_HEAD)
	var match_over := false
	if phase == Phase.LIVE:
		if mode == Mode.TDM:
			team_scores[attacker_team] = int(team_scores[attacker_team]) + 1
		elif mode == Mode.GUNGAME:
			team_scores[attacker_team] = int(team_scores[attacker_team]) + 1
			roster[attacker_id]["level"] = int(roster[attacker_id]["level"]) + 1
			if int(roster[attacker_id]["level"]) >= WeaponDB.GUN_GAME_ORDER.size():
				match_over = true
			elif players.has(attacker_id):
				players[attacker_id].rpc("receive_loadout", _primary_for(attacker_id))
	_broadcast_roster()
	if match_over:
		_server_end_match(attacker_team, attacker_id)
		return
	if phase == Phase.WARMUP:
		_server_schedule_respawn(target_id, WARMUP_RESPAWN_DELAY)
	elif phase == Phase.LIVE and mode != Mode.ELIMINATION:
		_server_schedule_respawn(target_id, RESPAWN_DELAY)
	_server_check_round()

func _server_schedule_respawn(id: int, delay: float) -> void:
	get_tree().create_timer(delay).timeout.connect(_server_delayed_respawn.bind(id))

func _server_delayed_respawn(id: int) -> void:
	if not roster.has(id) or bool(roster[id]["alive"]):
		return
	var allowed := phase == Phase.WARMUP or (phase == Phase.LIVE and mode != Mode.ELIMINATION)
	if allowed:
		_server_respawn_player(id)
		_broadcast_roster()

func _server_respawn_player(id: int) -> void:
	if not players.has(id) or not roster.has(id):
		return
	var spawn := _spawn_for(id)
	roster[id]["alive"] = true
	players[id].rpc("receive_respawn", MAX_HEALTH, spawn["pos"], spawn["yaw"], _primary_for(id))

func _server_mark_dead(id: int) -> void:
	if not players.has(id) or not roster.has(id):
		return
	roster[id]["alive"] = false
	var node: Node = players[id]
	node.health = 0
	node.rpc("receive_health", 0, 0)
	node.rpc("receive_death", 0)
	_broadcast_roster()

@rpc("authority", "call_local", "reliable")
func announce_kill(killer_id: int, victim_id: int, weapon_id: int, headshot: bool) -> void:
	if not roster.has(killer_id) or not roster.has(victim_id):
		return
	if phase == Phase.LIVE:
		if killer_id == multiplayer.get_unique_id():
			stats["kills"] = int(stats["kills"]) + 1
		if victim_id == multiplayer.get_unique_id():
			stats["deaths"] = int(stats["deaths"]) + 1
	var weapon_name := String(WeaponDB.DATA[weapon_id]["name"]) if weapon_id >= 0 and weapon_id < WeaponDB.DATA.size() else "?"
	hud.add_kill(String(roster[killer_id]["name"]), TEAM_COLORS[int(roster[killer_id]["team"])], weapon_name,
		String(roster[victim_id]["name"]), TEAM_COLORS[int(roster[victim_id]["team"])], headshot)

# ------------------------------------------------- Manches (serveur)

func _process(delta: float) -> void:
	if backdrop != null and backdrop.is_active():
		backdrop.update(delta)
	if not game_started or not multiplayer.has_multiplayer_peer():
		return
	stats["play_time"] = float(stats["play_time"]) + delta
	if not multiplayer.is_server():
		ping_timer -= delta
		if ping_timer <= 0.0:
			ping_timer = 2.0
			rpc_id(1, "ping_request", Time.get_ticks_msec())
	elif ping_ms != 0:
		ping_ms = 0
	if multiplayer.is_server():
		_server_update(delta)
	elif phase_time_left > 0.0:
		phase_time_left = maxf(0.0, phase_time_left - delta)
	_update_hud(delta)

func _server_update(delta: float) -> void:
	match phase:
		Phase.WARMUP:
			var counts := _team_counts()
			if counts[0] > 0 and counts[1] > 0:
				if phase_time_left < 0.0:
					phase_time_left = WARMUP_START_DELAY
					_broadcast_state()
				else:
					phase_time_left -= delta
					if phase_time_left <= 0.0:
						_server_start_match()
			elif phase_time_left >= 0.0:
				phase_time_left = -1.0
				_broadcast_state()
		Phase.FREEZE:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_set_phase(Phase.LIVE, _live_duration())
		Phase.LIVE:
			phase_time_left -= delta
			_server_check_round()
		Phase.ROUND_END:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_start_round()
		Phase.MATCH_END:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_rotate_map()
				_server_enter_warmup()
	state_sync_timer += delta
	if state_sync_timer >= 1.0:
		state_sync_timer = 0.0
		_broadcast_state()

func _server_set_phase(new_phase: int, duration: float) -> void:
	if phase != new_phase:
		_log("Phase : %s (%s, carte %s)" % [PHASE_NAMES[new_phase], MODE_NAMES[mode], map_id])
	phase = new_phase
	phase_time_left = duration
	_phase_changed_local()
	_broadcast_state()

func _broadcast_state() -> void:
	rpc("sync_game_state", phase, phase_time_left, team_scores, round_number, last_result, match_winner_id)

@rpc("authority", "call_remote", "reliable")
func sync_game_state(new_phase: int, time_left: float, scores: Array, round_no: int, result: int, winner_id: int) -> void:
	var changed := new_phase != phase
	phase = new_phase
	phase_time_left = time_left
	team_scores = scores
	round_number = round_no
	last_result = result
	match_winner_id = winner_id
	if changed:
		_phase_changed_local()

func _phase_changed_local() -> void:
	_apply_phase_to_local_player()
	_refresh_info()
	var local_id := multiplayer.get_unique_id()
	if phase == Phase.LIVE and sfx != null:
		sfx.play("go", -4.0)
	elif phase == Phase.MATCH_END and roster.has(local_id):
		var my_team := int(roster[local_id]["team"])
		var won := (mode == Mode.GUNGAME and match_winner_id == local_id) or (mode != Mode.GUNGAME and last_result == my_team)
		if last_result >= 0 and last_result < 2:
			sfx.play("win" if won else "lose", -3.0)
		stats["matches"] = int(stats["matches"]) + 1
		if won:
			stats["wins"] = int(stats["wins"]) + 1
		_save_all()
		_refresh_stats()

func _apply_phase_to_local_player() -> void:
	var id := multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0
	if players.has(id) and is_instance_valid(players[id]):
		players[id].frozen = phase == Phase.FREEZE
		players[id].fire_allowed = phase == Phase.WARMUP or phase == Phase.LIVE

func _server_start_match() -> void:
	team_scores = [0, 0]
	round_number = 0
	match_winner_id = -1
	for id in roster:
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
		roster[id]["level"] = 0
	_server_start_round()

func _live_duration() -> float:
	match mode:
		Mode.TDM:
			return TDM_TIME
		Mode.GUNGAME:
			return GG_TIME
	return ROUND_TIME

func _server_end_match(winner_team: int, winner_id: int) -> void:
	last_result = winner_team
	match_winner_id = winner_id
	_server_set_phase(Phase.MATCH_END, MATCH_END_TIME)

func _server_start_round() -> void:
	round_number += 1
	last_result = -1
	for id in roster.keys():
		_server_respawn_player(int(id))
	_broadcast_roster()
	_server_set_phase(Phase.FREEZE, FREEZE_TIME if mode == Mode.ELIMINATION else START_FREEZE_OTHER)

func _server_enter_warmup() -> void:
	team_scores = [0, 0]
	round_number = 0
	last_result = -1
	match_winner_id = -1
	for id in roster.keys():
		roster[id]["level"] = 0
	for id in roster.keys():
		_server_respawn_player(int(id))
	_broadcast_roster()
	_server_set_phase(Phase.WARMUP, -1.0)

func _server_check_round() -> void:
	if not multiplayer.is_server():
		return
	if phase != Phase.LIVE and phase != Phase.FREEZE and phase != Phase.ROUND_END and phase != Phase.MATCH_END:
		return
	var total := [0, 0]
	var alive := [0, 0]
	for id in roster:
		var t := int(roster[id]["team"])
		total[t] += 1
		if bool(roster[id]["alive"]):
			alive[t] += 1
	# Une équipe est vide : retour à l'échauffement.
	if total[0] == 0 or total[1] == 0:
		_server_enter_warmup()
		return
	if phase != Phase.LIVE:
		return
	if mode == Mode.TDM:
		if int(team_scores[0]) >= TDM_KILL_LIMIT or int(team_scores[1]) >= TDM_KILL_LIMIT or phase_time_left <= 0.0:
			var tdm_winner := 2
			if int(team_scores[0]) > int(team_scores[1]):
				tdm_winner = 0
			elif int(team_scores[1]) > int(team_scores[0]):
				tdm_winner = 1
			_server_end_match(tdm_winner, -1)
		return
	if mode == Mode.GUNGAME:
		if phase_time_left <= 0.0:
			var best_id := -1
			for id in roster:
				if best_id == -1 or int(roster[id]["level"]) > int(roster[best_id]["level"]) \
						or (int(roster[id]["level"]) == int(roster[best_id]["level"]) and int(roster[id]["kills"]) > int(roster[best_id]["kills"])):
					best_id = int(id)
			_server_end_match(int(roster[best_id]["team"]) if best_id != -1 else 2, best_id)
		return
	if alive[0] == 0 or alive[1] == 0 or phase_time_left <= 0.0:
		var winner := 2
		if alive[0] > alive[1]:
			winner = 0
		elif alive[1] > alive[0]:
			winner = 1
		_server_end_round(winner)

func _server_end_round(winner: int) -> void:
	last_result = winner
	if winner < 2:
		team_scores[winner] = int(team_scores[winner]) + 1
		if int(team_scores[winner]) >= ROUNDS_TO_WIN:
			_server_set_phase(Phase.MATCH_END, MATCH_END_TIME)
			return
	_server_set_phase(Phase.ROUND_END, ROUND_END_TIME)

# ------------------------------------------------------------------ HUD

func _team_text(team: int) -> String:
	return TEAM_NAMES[team] if team >= 0 and team < 2 else ""

func _update_hud(delta: float) -> void:
	if dedicated:
		return
	hud.set_scores(TEAM_NAMES[0], int(team_scores[0]), TEAM_NAMES[1], int(team_scores[1]))
	var seconds := int(ceil(phase_time_left))
	var message := ""
	var message_color := Color.WHITE
	var timer_text := ""
	var subtitle: String = MODE_NAMES[mode]
	var elimination := mode == Mode.ELIMINATION
	match phase:
		Phase.WARMUP:
			timer_text = "ÉCHAUFFEMENT"
			if phase_time_left >= 0.0:
				message = "La partie commence dans %d" % seconds
			else:
				message = "En attente d'adversaires"
				if multiplayer.is_server():
					if invite_code != "":
						message += "\nCode d'invitation (déjà copié) : %s" % invite_code
					elif invite_failed:
						message += "\nLes amis ne peuvent pas te joindre : appuie sur Échap pour les détails"
		Phase.FREEZE:
			timer_text = "PRÉPAREZ-VOUS"
			subtitle = ("MANCHE %d" % round_number) if elimination else MODE_NAMES[mode]
			message = "%d" % seconds
		Phase.LIVE:
			timer_text = "%d:%02d" % [seconds / 60, seconds % 60]
			if mode == Mode.TDM:
				subtitle = "Objectif %d éliminations" % TDM_KILL_LIMIT
			elif elimination:
				subtitle = "MANCHE %d  •  premier à %d" % [round_number, ROUNDS_TO_WIN]
		Phase.ROUND_END:
			timer_text = "MANCHE %d" % round_number
			if last_result >= 0 and last_result < 2:
				message = "Manche remportée par %s" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
			else:
				message = "Égalité"
		Phase.MATCH_END:
			timer_text = "FIN DE PARTIE"
			if mode == Mode.GUNGAME and roster.has(match_winner_id):
				message = "%s GAGNE !" % String(roster[match_winner_id]["name"])
				message_color = TEAM_COLORS[int(roster[match_winner_id]["team"])]
			elif last_result >= 0 and last_result < 2:
				message = "VICTOIRE %s !" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
			else:
				message = "ÉGALITÉ"
	hud.set_timer(timer_text, subtitle)
	hud.set_center(message, message_color)

	var count_second := seconds if (phase == Phase.FREEZE or (phase == Phase.WARMUP and phase_time_left >= 0.0)) else -1
	if count_second != last_tick_second:
		last_tick_second = count_second
		if count_second >= 1 and count_second <= 3:
			sfx.play("tick", -6.0)
	hud.set_fps("%d FPS" % Engine.get_frames_per_second() + ("" if ping_ms < 0 else "   |   Ping %d ms" % ping_ms), bool(settings["show_fps"]))

	var local_id := multiplayer.get_unique_id()
	var local = players.get(local_id)
	var has_local: bool = local != null and is_instance_valid(local)
	var is_dead: bool = has_local and local.health <= 0
	hud.set_dead(is_dead and (phase == Phase.LIVE or phase == Phase.FREEZE), "ÉLIMINÉ — prochaine manche bientôt" if elimination else "Réapparition…")

	if mode == Mode.GUNGAME and roster.has(local_id):
		var total: int = WeaponDB.GUN_GAME_ORDER.size()
		hud.set_level("NIVEAU %d / %d" % [mini(int(roster[local_id]["level"]) + 1, total), total])
	else:
		hud.set_level("")

	if has_local and local.health > 0:
		hud.set_crosshair_spread(local.crosshair_spread())
		if local.is_reloading:
			hud.set_reload(true, 1.0 - clampf(local.reload_timer / local.reload_total, 0.0, 1.0))
		else:
			hud.set_reload(false, 0.0)
		hud.set_radar(_radar_dots(local))

	var show_board := Input.is_key_pressed(KEY_TAB) or phase == Phase.MATCH_END
	scoreboard_refresh -= delta
	if show_board != scoreboard_panel.visible or (show_board and scoreboard_refresh <= 0.0):
		scoreboard_panel.visible = show_board
		scoreboard_refresh = 0.5
		if show_board:
			_rebuild_scoreboard()

# Coéquipiers vivants vus du dessus (l'avant du joueur en haut du radar).
func _radar_dots(local: Node) -> Array:
	var dots: Array = []
	var yaw: float = local.rotation.y
	var forward := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	for id in players:
		var other = players[id]
		if other == local or not is_instance_valid(other) or other.team != local.team or other.health <= 0:
			continue
		var rel := Vector2(other.global_position.x - local.global_position.x, other.global_position.z - local.global_position.z)
		var offset := Vector2(rel.dot(right), -rel.dot(forward)) * (RADAR_PIXELS / RADAR_RANGE)
		if offset.length() > RADAR_PIXELS - 7.0:
			offset = offset.normalized() * (RADAR_PIXELS - 7.0)
		dots.append({"offset": offset, "color": TEAM_COLORS[other.team]})
	return dots

func _rebuild_scoreboard() -> void:
	for child in scoreboard_content.get_children():
		scoreboard_content.remove_child(child)
		child.queue_free()
	var local_id := multiplayer.get_unique_id()
	for t in range(2):
		var column := VBoxContainer.new()
		column.custom_minimum_size = Vector2(300, 0)
		var header := Label.new()
		header.text = "%s   —   %d" % [TEAM_NAMES[t], int(team_scores[t])]
		_style_label(header, 24, TEAM_COLORS[t])
		column.add_child(header)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 22)
		for title in ["Joueur", "K", "D"]:
			var head := Label.new()
			head.text = title
			head.add_theme_color_override("font_color", Color(0.6, 0.7, 0.78))
			if title == "Joueur":
				head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(head)
		var ids: Array = []
		for id in roster:
			if int(roster[id]["team"]) == t:
				ids.append(int(id))
		ids.sort_custom(func(a, b): return int(roster[a]["kills"]) > int(roster[b]["kills"]))
		for id in ids:
			var info: Dictionary = roster[id]
			var color := Color.WHITE
			if not bool(info["alive"]):
				color = Color(0.55, 0.58, 0.62)
			elif id == local_id:
				color = Color(1.0, 0.95, 0.5)
			for value in [String(info["name"]), str(int(info["kills"])), str(int(info["deaths"]))]:
				var cell := Label.new()
				cell.text = value
				cell.add_theme_color_override("font_color", color)
				if value == String(info["name"]):
					cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(cell)
		column.add_child(grid)
		scoreboard_content.add_child(column)
	_set_mouse_ignore(scoreboard_content)

func _refresh_info() -> void:
	if hud != null:
		hud.set_info("JOUEURS %d/%d   •   %s   •   %s" % [roster.size(), MAX_PLAYERS, String(map_info.get("name", "?")), MODE_NAMES[mode]])

func _on_health_changed(value: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		hud.set_health(value, MAX_HEALTH)
		if value < last_health:
			sfx.play("die" if value <= 0 else "hurt", -2.0)
			hud.flash_damage()
		last_health = value

# Indicateur de direction des dégâts : angle de l'attaquant par rapport à la direction du regard.
func _on_damaged(attacker_id: int, peer_id: int) -> void:
	var local_id := multiplayer.get_unique_id()
	if peer_id != local_id or not players.has(attacker_id) or attacker_id == local_id:
		return
	var me = players[local_id]
	var attacker = players[attacker_id]
	if not is_instance_valid(me) or not is_instance_valid(attacker):
		return
	var yaw: float = me.rotation.y
	var rel := Vector2(attacker.global_position.x - me.global_position.x, attacker.global_position.z - me.global_position.z)
	var forward := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	hud.add_damage_direction(atan2(rel.dot(right), rel.dot(forward)))

func _on_weapon_changed(id: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id() and hud != null:
		hud.set_weapon(String(WeaponDB.DATA[id]["name"]))

func _on_zoom_changed(active: bool, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		hud.set_scope(active)

func _on_hit_confirmed(zone: int) -> void:
	var head := zone == WeaponDB.ZONE_HEAD
	sfx.play("hit", -2.0 if head else -4.0, 1.6 if head else 1.0)
	hud.hit_marker(head)

func _on_ammo_changed(current: int, reserve: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id() and players.has(peer_id) and is_instance_valid(players[peer_id]):
		hud.set_ammo(current, reserve, int(players[peer_id].wd()["mag"]))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		settings["fullscreen"] = not bool(settings["fullscreen"])
		_apply_settings()
		_save_all()
		return
	if event.is_action_pressed("ui_cancel"):
		if settings_open:
			_close_settings()
		elif game_started:
			_set_pause(not pause_open)

