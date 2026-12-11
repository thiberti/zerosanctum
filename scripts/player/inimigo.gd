extends CharacterBody2D

@export var vida_maxima: float = 30.0
@export var velocidade: float = 50.0
@export var velocidade_perseguicao: float = 80.0
@export var alcance_visao: float = 180.0
@export var dano_ataque: float = 15.0
@export var alcance_ataque: float = 70.0
@export var tempo_recarga: float = 1.2

# Ligue para ver no painel Output por que ele virou
const DEPURAR := false
# Distância à frente onde ele procura chão
const DISTANCIA_BORDA := 28.0
# Quadro da animação "atacar" em que a garra acerta (0 a 3)
const FRAME_GOLPE := 2

# --- Spritesheet: células de 150x117, uma animação por linha ---
const SHEET := preload("res://assets/sprites/inimigos/inimigo.png")
const LARGURA_QUADRO := 150
const ALTURA_QUADRO := 117

# nome: [linha, [colunas], fps, repetir]
const ANIMACOES := {
	"parado": [0, [0, 1, 2, 3], 5.0, true],
	"andar": [1, [0, 1, 2, 3, 4], 8.0, true],
	"atacar": [2, [0, 1, 2, 3], 8.0, false],
	"dano": [3, [0, 1], 8.0, false],
	"morte": [4, [0, 1, 2, 3, 4], 8.0, false],
}

var vida_atual: float
var direcao: float = -1.0
var recarga: float = 0.0
var tempo_virada: float = 0.0
var em_perseguicao: bool = false
var atacando: bool = false
var golpe_dado: bool = false
var machucado: bool = false
var morrendo: bool = false
var gravidade: float = ProjectSettings.get_setting("physics/2d/default_gravity")

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var area_dano: Area2D = $AreaDano


func _ready() -> void:
	vida_atual = vida_maxima
	_montar_animacoes()
	sprite.frame_changed.connect(_ao_mudar_quadro)
	_virar(direcao)


func _montar_animacoes() -> void:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for nome in ANIMACOES:
		var dados: Array = ANIMACOES[nome]
		frames.add_animation(nome)
		frames.set_animation_speed(nome, dados[2])
		frames.set_animation_loop(nome, dados[3])
		for coluna in dados[1]:
			var tex := AtlasTexture.new()
			tex.atlas = SHEET
			tex.region = Rect2(
				coluna * LARGURA_QUADRO, dados[0] * ALTURA_QUADRO,
				LARGURA_QUADRO, ALTURA_QUADRO)
			frames.add_frame(nome, tex)
	sprite.sprite_frames = frames
	sprite.play("parado")


# Usa o próprio corpo: desloca para frente e testa se há chão logo abaixo
func _ha_chao_a_frente() -> bool:
	var origem := global_transform.translated(Vector2(direcao * DISTANCIA_BORDA, 0.0))
	return test_move(origem, Vector2(0.0, 16.0))


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += gravidade * delta

	# Parado durante ataque, dano ou morte
	if morrendo or machucado or atacando:
		velocity.x = 0.0
		move_and_slide()
		return

	recarga = maxf(recarga - delta, 0.0)
	tempo_virada = maxf(tempo_virada - delta, 0.0)

	# --- Percepção do jogador ---
	var jogador := get_tree().get_first_node_in_group("jogador")
	var dx: float = 0.0
	var dy: float = 999.0
	if jogador:
		dx = jogador.global_position.x - global_position.x
		dy = absf(jogador.global_position.y - global_position.y)
		# Vê à frente; atrás só percebe se estiver bem perto
		var ve: bool = absf(dx) < alcance_visao and dy < 80.0 \
			and (dx * direcao > 0.0 or absf(dx) < 80.0)
		if ve:
			em_perseguicao = true
		elif absf(dx) > alcance_visao * 1.5 or dy > 120.0:
			em_perseguicao = false
	else:
		em_perseguicao = false

	# --- Perto o bastante: ataca (ou espera a recarga) ---
	if jogador and absf(dx) < alcance_ataque and dy < 60.0:
		if absf(dx) > 4.0:
			_virar(signf(dx))
		velocity.x = 0.0
		move_and_slide()
		if recarga <= 0.0:
			_atacar()
		else:
			_tocar("parado")
		return

	# --- Persegue o jogador ---
	if em_perseguicao and absf(dx) > 4.0:
		_virar(signf(dx))

	var borda := is_on_floor() and not _ha_chao_a_frente()

	if em_perseguicao and borda:
		velocity.x = 0.0 # não se joga em buracos
		_tocar("parado")
	else:
		velocity.x = direcao * (velocidade_perseguicao if em_perseguicao else velocidade)
		_tocar("andar")
	move_and_slide()

	# --- Patrulha: vira na parede ou na beira do chão ---
	if not em_perseguicao and tempo_virada <= 0.0 and (is_on_wall() or borda):
		if DEPURAR:
			print("Inimigo virou por: ", "BORDA" if borda else "PAREDE")
		_virar(-direcao)
		tempo_virada = 0.5


func _virar(sentido: float) -> void:
	if sentido == 0.0:
		return
	direcao = sentido
	sprite.flip_h = direcao < 0.0 # a arte original olha para a direita


func _tocar(nome: String) -> void:
	if sprite.animation != nome:
		sprite.play(nome)


func _atacar() -> void:
	atacando = true
	golpe_dado = false
	recarga = tempo_recarga
	sprite.play("atacar")
	await sprite.animation_finished
	atacando = false


# O dano é aplicado exatamente no quadro em que a garra acerta
func _ao_mudar_quadro() -> void:
	if sprite.animation == "atacar" and sprite.frame == FRAME_GOLPE and not golpe_dado:
		golpe_dado = true
		_aplicar_golpe()


func _aplicar_golpe() -> void:
	var jogador := get_tree().get_first_node_in_group("jogador")
	if not jogador:
		return
	var dx: float = jogador.global_position.x - global_position.x
	var dy: float = absf(jogador.global_position.y - global_position.y)
	# O golpe só acerta à frente do demônio
	if absf(dx) < alcance_ataque + 10.0 and dy < 60.0 and dx * direcao >= -10.0:
		if jogador.has_method("receber_dano"):
			jogador.receber_dano(dano_ataque)


func receber_dano(quantidade: float) -> void:
	if morrendo:
		return
	vida_atual -= quantidade
	if vida_atual <= 0.0:
		_morrer()
		return
	machucado = true
	sprite.play("dano")
	await get_tree().create_timer(0.35).timeout
	machucado = false


func _morrer() -> void:
	morrendo = true
	collision_layer = 0 # o golpe do jogador deixa de enxergá-lo
	area_dano.set_deferred("monitoring", false)
	sprite.play("morte")
	await sprite.animation_finished
	await get_tree().create_timer(0.6).timeout # deixa a chama aparecer
	queue_free()
