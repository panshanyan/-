# 飛機的 Jolt 剛體：每格把 JSBSim 算好的速度交給 Jolt，由 Jolt 處理翼尖、機頭、機尾、機腹的碰撞與摩擦
class_name PlaneBody
extends RigidBody3D

const L_GROUND := 1 << 8
const L_PLANE := 1 << 9
const L_DEBRIS := 1 << 10
var fm: JsbModel
var armed := false
var ground: GroundBody
var _shape_hard := []
var _pv := Vector3.ZERO
var _pw := Vector3.ZERO
var _pp := Vector3.ZERO
var _pq := Quaternion.IDENTITY
var _fresh := false

func setup(m: JsbModel) -> void:
	fm = m; name = "PlaneBody"
	collision_layer = L_PLANE; collision_mask = L_GROUND
	custom_integrator = true; can_sleep = false; gravity_scale = 0.0
	mass = m.spec.mass; center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = Vector3.ZERO
	inertia = m.inertia * (m.T.inertia / 100.0) * (m.T.mass / 100.0)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; linear_damp = 0; angular_damp = 0
	contact_monitor = true; max_contacts_reported = 8
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var pm := PhysicsMaterial.new(); pm.friction = 0.45; pm.bounce = 0.12 * m.T.bounce / 100.0; physics_material_override = pm
	var rad: float = clamp(m.spec.span * 0.012, 0.012, 0.03)
	for i in m.hard.size():
		var h: Dictionary = m.hard[i]
		var cs := CollisionShape3D.new(); var s := SphereShape3D.new(); s.radius = rad; s.margin = 0.002; cs.shape = s
		var p := Vector3(h.x, h.y, h.z)
		cs.position = p + (Vector3(0, -rad, 0) if p.y > 0.1 and absf(h.x) < 0.01 else Vector3(0, rad, 0))      # 球面剛好碰到原本的接觸點
		add_child(cs); _shape_hard.append(i)

func ground_ready() -> bool: return ground != null and is_instance_valid(ground) and ground.ready_at(fm.cgp)
func rearm() -> void: armed = false; _fresh = false; collision_mask = 0
func disarm() -> void: armed = false; collision_mask = 0; collision_layer = 0

# 飛行計算後：把姿態與速度交給 Jolt
func drive(dt: float) -> void:
	if fm.agl > 3.0 + fm.spec.span or not ground_ready():     # 離地夠高就不用碰撞
		collision_mask = 0; armed = false; return
	collision_mask = L_GROUND; collision_layer = L_PLANE
	_pv = fm.vel; _pw = fm.q * fm.w; _pq = fm.q
	_pp = fm.cgp - fm.vel * dt                              # Jolt 這一格會自己往前推 v·dt
	var ang := _pw * dt
	var q0 := (Quaternion(ang.normalized(), -ang.length()) * fm.q).normalized() if ang.length() > 1e-7 else fm.q
	global_transform = Transform3D(Basis(q0), _pp)
	linear_velocity = _pv; angular_velocity = _pw
	armed = true

func _integrate_forces(_s: PhysicsDirectBodyState3D) -> void: pass

# 讀 Jolt 的結果：沒有碰撞就回傳空字典（繼續用 JSBSim 自己的狀態）
func take() -> Dictionary:
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	if st == null or st.get_contact_count() == 0: return {}
	var v := st.linear_velocity; var av := st.angular_velocity
	if v.distance_to(_pv) < 1e-3 and av.distance_to(_pw) < 1e-2: return {}
	var hits := []
	for i in st.get_contact_count():
		var hi: int = _shape_hard[st.get_contact_local_shape(i)]
		var r := _pq * Vector3(fm.hard[hi].x, fm.hard[hi].y, fm.hard[hi].z)
		var u := _pv + _pw.cross(r); var n := st.get_contact_local_normal(i)
		if n.y < 0: n = -n
		var vn := -u.dot(n)
		hits.append({"i": hi, "vn": vn, "vt": (u + n * vn).length()})
	return {"v": v, "w": av, "p": st.transform.origin, "q": st.transform.basis.get_rotation_quaternion(), "hits": hits}
