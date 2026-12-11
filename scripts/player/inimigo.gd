extends CharacterBody2D

@export var vida_maxima: float = 30.0
@export var velocidade: float = 50.0
@export var velocidade_perseguicao: float = 80.0
@export var alcance_visao: float = 260.0
@export var dano_contato: float = 5.0
@export var dano_ataque: float = 15.0
@export var alcance_ataque: float = 70.0
@export var tempo_recarga: float = 1.2

# Ligue para ver no painel Output por que ele virou (depois pode desligar)
const DEPURAR := true
# Distância à frente onde ele procura chão (aumente se ele cair nas bordas)
const DISTANCIA_BORDA := 28.0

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
var atacando: bool = false
var machucado: bool = false
var morrendo: bool = false
var gravidade: float = ProjectSettings.get_setting("physics/2d/default_gravity")

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var area_dano: Area2D = $AreaDano


func _ready() -> void:
	vida_atual = vida_maxima
	_montar_animacoes()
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

	var perseguindo := false
	var jogador := get_tree().get_first_node_in_group("jogador")
	if jogador:
		var dx: float = jogador.global_position.x - global_position.x
		var dy: float = absf(jogador.global_position.y - global_position.y)
		if absf(dx) < alcance_ataque and dy < 60.0:
			# Perto o bastante: ataca ou espera a recarga
			if absf(dx) > 4.0:
				_virar(signf(dx))
			velocity.x = 0.0
			move_and_slide()
			if recarga <= 0.0:
				_atacar()
			else:
				_tocar("parado")
				_dano_de_contato()
			return
		elif absf(dx) < alcance_visao and dy < 80.0:
			perseguindo = true
			_virar(signf(dx))

	var borda := is_on_floor() and not _ha_chao_a_frente()

	if perseguindo and borda:
		velocity.x = 0.0 # não se joga em buracos
		_tocar("parado")
	else:
		velocity.x = direcao * (velocidade_perseguicao if perseguindo else velocidade)
		_tocar("andar")
	move_and_slide()

	# Patrulha: vira na parede ou na beira do chão
	if not perseguindo and tempo_virada <= 0.0 and (is_on_wall() or borda):
		if DEPURAR:
			print("Inimigo virou por: ", "BORDA" if borda else "PAREDE")
		_virar(-direcao)
		tempo_virada = 0.5

	_dano_de_contato()


func _dano_de_contato() -> void:
	for corpo in area_dano.get_overlapping_bodies():
		if corpo.has_method("receber_dano"):
			corpo.receber_dano(dano_contato)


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
	recarga = tempo_recarga
	sprite.play("atacar")
	await get_tree().create_timer(0.25).timeout # momento da garrada
	if morrendo or machucado:
		atacando = false
		return
	_aplicar_golpe()
	await sprite.animation_finished
	atacando = false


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
