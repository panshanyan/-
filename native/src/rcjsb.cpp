// JSBSim ↔ Godot 橋接
//  - 飛行動力（氣動力、馬達、螺旋槳、六自由度積分）全部由 JSBSim 計算，飛機設定檔由 scripts/jsb_builder.gd 產生
//  - 起落架彈簧／阻尼／輪胎摩擦在這裡每小步計算，地面高度由 Godot（Jolt）偵測後傳入，力量以 external_reactions 餵給 JSBSim
//  - 座標：Godot（右 +X、上 +Y、前 -Z）↔ JSBSim 機身（前 X、右 Y、下 Z）與 NED，兩者用同一個對應 (x,y,z) → (-z, x, -y)
#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include "FGFDMExec.h"
#include "initialization/FGInitialCondition.h"
#include "input_output/FGLog.h"
#include "models/FGAccelerations.h"
#include "models/FGInertial.h"
#include "models/FGPropagate.h"
#include "models/FGPropulsion.h"
#include "models/propulsion/FGEngine.h"
#include "models/propulsion/FGPropeller.h"

using namespace godot;
using JSBSim::FGColumnVector3;
using JSBSim::FGQuaternion;

namespace {
constexpr double FT = 0.3048, LBF = 4.4482216152605, LBFT = 1.3558179483314;
struct V3 {
	double x = 0, y = 0, z = 0;
	V3 operator+(const V3 &o) const { return { x + o.x, y + o.y, z + o.z }; }
	V3 operator-(const V3 &o) const { return { x - o.x, y - o.y, z - o.z }; }
	V3 operator*(double k) const { return { x * k, y * k, z * k }; }
	double dot(const V3 &o) const { return x * o.x + y * o.y + z * o.z; }
	V3 cross(const V3 &o) const { return { y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x }; }
	double len() const { return std::sqrt(dot(*this)); }
};
struct Q4 {
	double w = 1, x = 0, y = 0, z = 0;
	V3 rot(const V3 &v) const {
		V3 u{ x, y, z };
		V3 t = u.cross(v) * 2.0;
		return v + t * w + u.cross(t);
	}
	V3 inv(const V3 &v) const { return Q4{ w, -x, -y, -z }.rot(v); }
};

class Quiet : public JSBSim::FGLogger {
public:
	std::string err;
	void Message(const std::string &m) override {
		if (log_level >= JSBSim::LogLevel::ERROR && log_level != JSBSim::LogLevel::STDOUT && err.size() < 4000) err += m;
	}
};

struct Wheel { V3 r; double steer = 0; double h = -1e9; V3 n{ 0, 0, -1 }; };   // 機身座標（相對重心）、地面高度與法線（NED）
struct Lag { SGPropertyNode *src, *dst, *rate; double k; };
}

class JsbFlight : public RefCounted {
	GDCLASS(JsbFlight, RefCounted)

	std::unique_ptr<JSBSim::FGFDMExec> ex;
	std::shared_ptr<Quiet> log = std::make_shared<Quiet>();
	std::string error;
	SGPropertyNode *fx = nullptr, *fy = nullptr, *fz = nullptr, *ml = nullptr, *mm = nullptr, *mn = nullptr;
	std::vector<Lag> lags;
	std::vector<Wheel> wheels;
	// 起落架
	double gk = 800, gc = 15, gcr = 15, gmax = 200, mu = 0.7, roll_mu = 0.065;
	// 狀態（NED／機身，公制）
	double px = 0, py = 0, pz = 0;
	V3 v, w;
	Q4 q;
	double last[13] = { 0, 0, 0, 1e99 };
	// 動力
	int ne = 0;
	double kv = 0, volt = 0, rbat = 0, vb = 0, amps = 0;
	double dt = 1.0 / 480.0;

	std::string prop(const String &s) const { return std::string(s.utf8().get_data()); }

	void push_state() {
		auto P = ex->GetPropagate();
		FGQuaternion ql;
		ql(1) = q.w; ql(2) = q.x; ql(3) = q.y; ql(4) = q.z;
		P->SetInertialOrientation(P->GetTi2l().GetQuaternion() * ql);
		const FGColumnVector3 om = ex->GetInertial()->GetOmegaPlanet();
		FGColumnVector3 vn(v.x / FT, v.y / FT, v.z / FT);
		P->SetInertialVelocity(P->GetTl2i() * vn + om * P->GetInertialPosition());
		P->SetInertialRates(FGColumnVector3(w.x, w.y, w.z) + P->GetTi2b() * om);
	}
	void pull_state() {
		auto P = ex->GetPropagate();
		const FGColumnVector3 &vn = P->GetVel();
		const FGColumnVector3 &om = P->GetPQR();
		const FGQuaternion ql = P->GetTl2b().GetQuaternion();
		v = { vn(1) * FT, vn(2) * FT, vn(3) * FT };
		w = { om(1), om(2), om(3) };
		q = { ql(1), ql(2), ql(3), ql(4) };
	}
	void set_ext(const V3 &F, const V3 &M) {
		fx->setDoubleValue(F.x / LBF); fy->setDoubleValue(F.y / LBF); fz->setDoubleValue(F.z / LBF);
		ml->setDoubleValue(M.x / LBFT); mm->setDoubleValue(M.y / LBFT); mn->setDoubleValue(M.z / LBFT);
	}
	// 油門 → 有效電壓比：電池電壓隨電流下降；收油門時電調不煞車（自由轉動）
	void power(double thr, int64_t fail) {
		if (ne == 0) return;
		double tot = 0;
		auto Pr = ex->GetPropulsion();
		for (int i = 0; i < ne; i++) {
			auto *th = Pr->GetEngine(i)->GetThruster();
			double rpm = th->GetRPM(), t = (fail >> i & 1) ? 0.0 : thr;
			double back = rpm / (kv * volt), e = std::max(t * vb / volt, back);
			ex->SetPropertyValue(cmd[i], e);
			tot += t * std::max(0.0, (e - back)) * volt / res;
			(void)th;
		}
		amps += (tot - amps) * std::min(1.0, dt / 0.03);
		vb = std::max(volt * 0.5, volt - amps * rbat);
	}
	double res = 0.1;
	std::vector<std::string> cmd;

	bool guard(const char *where, const std::exception &e) { error = std::string(where) + ": " + e.what() + "\n" + log->err; return false; }

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("load_model", "root", "model", "dt"), &JsbFlight::load_model);
		ClassDB::bind_method(D_METHOD("get_error"), &JsbFlight::get_error);
		ClassDB::bind_method(D_METHOD("setp", "name", "value"), &JsbFlight::setp);
		ClassDB::bind_method(D_METHOD("getp", "name"), &JsbFlight::getp);
		ClassDB::bind_method(D_METHOD("add_lag", "src", "dst", "rate", "k"), &JsbFlight::add_lag);
		ClassDB::bind_method(D_METHOD("set_motor", "engines", "kv", "volt", "coil", "battery"), &JsbFlight::set_motor);
		ClassDB::bind_method(D_METHOD("set_gear", "wheels", "k", "c", "rebound", "nmax", "mu", "roll"), &JsbFlight::set_gear);
		ClassDB::bind_method(D_METHOD("set_ground", "planes"), &JsbFlight::set_ground);
		ClassDB::bind_method(D_METHOD("set_rolling", "roll"), &JsbFlight::set_rolling);
		ClassDB::bind_method(D_METHOD("set_rpm", "rpm"), &JsbFlight::set_rpm);
		ClassDB::bind_method(D_METHOD("step", "n", "state", "throttle", "fail", "steer"), &JsbFlight::step);
		ClassDB::bind_method(D_METHOD("hold", "n", "state", "throttle"), &JsbFlight::hold);
	}

public:
	String get_error() const { return String::utf8(error.c_str()); }

	bool load_model(const String &root, const String &model, double step_dt) {
		try {
			log->err.clear();
			JSBSim::SetLogger(log);
			ex = std::make_unique<JSBSim::FGFDMExec>();
			ex->SetDebugLevel(0);
			dt = step_dt;
			SGPath r = SGPath::fromUtf8(root.utf8().get_data());
			ex->SetRootDir(r);
			ex->SetAircraftPath(SGPath("aircraft"));
			ex->SetEnginePath(SGPath("engine"));
			ex->SetSystemsPath(SGPath("systems"));
			ex->Setdt(dt);
			if (!ex->LoadModel(prop(model))) { error = "LoadModel failed\n" + log->err; ex.reset(); return false; }
			auto ic = ex->GetIC();
			ic->SetLatitudeDegIC(22.58);        // 屏東竹田一帶，只影響重力與空氣密度
			ic->SetLongitudeDegIC(120.54);
			ic->SetAltitudeASLFtIC(100.0);
			ic->SetVcalibratedKtsIC(0.0);
			ex->RunIC();
			auto pm = ex->GetPropertyManager();
			fx = pm->GetNode("external_reactions/gx/magnitude", true); fy = pm->GetNode("external_reactions/gy/magnitude", true); fz = pm->GetNode("external_reactions/gz/magnitude", true);
			ml = pm->GetNode("external_reactions/ml/magnitude-lbsft", true); mm = pm->GetNode("external_reactions/mm/magnitude-lbsft", true); mn = pm->GetNode("external_reactions/mn/magnitude-lbsft", true);
			lags.clear(); wheels.clear(); ne = 0; cmd.clear(); last[3] = 1e99; error.clear();
			return true;
		} catch (const std::exception &e) { guard("load", e); ex.reset(); return false; }
		catch (...) { error = "load: unknown\n" + log->err; ex.reset(); return false; }
	}
	void setp(const String &n, double val) { if (ex) ex->SetPropertyValue(prop(n), val); }
	double getp(const String &n) { return ex ? ex->GetPropertyValue(prop(n)) : 0.0; }

	// 一階延遲：dst += (src-dst)*min(1, dt*k*max(rate,3))；用在失速遲滯與下洗
	void add_lag(const String &src, const String &dst, const String &rate, double k) {
		if (!ex) return;
		auto pm = ex->GetPropertyManager();
		lags.push_back({ pm->GetNode(prop(src), true), pm->GetNode(prop(dst), true), rate.is_empty() ? nullptr : pm->GetNode(prop(rate), true), k });
	}
	void set_motor(int n, double kv_, double volt_, double coil, double bat) {
		ne = n; kv = kv_; volt = volt_; res = coil; rbat = bat; vb = volt_; amps = 0; cmd.clear();
		for (int i = 0; i < n; i++) cmd.push_back("fcs/throttle-cmd-norm[" + std::to_string(i) + "]");
	}
	void set_gear(const PackedFloat64Array &a, double k, double c, double rebound, double nmax, double mu_, double roll) {
		wheels.clear();
		for (int i = 0; i + 3 < a.size(); i += 4) { Wheel h; h.r = { a[i], a[i + 1], a[i + 2] }; h.steer = a[i + 3]; wheels.push_back(h); }
		gk = k; gc = c; gcr = rebound; gmax = nmax; mu = mu_; roll_mu = roll;
	}
	void set_rolling(double r) { roll_mu = r; }
	// 每輪 4 個數：地面高度（公尺，上為正）、法線 x,y,z（Godot 座標）
	void set_ground(const PackedFloat64Array &a) {
		for (size_t i = 0; i < wheels.size() && int(i * 4 + 3) < a.size(); i++) {
			wheels[i].h = a[i * 4];
			wheels[i].n = { -a[i * 4 + 3], a[i * 4 + 1], -a[i * 4 + 2] };
		}
	}
	void set_rpm(double rpm) {
		if (!ex) return;
		for (int i = 0; i < ne; i++) ex->GetPropulsion()->GetEngine(i)->GetThruster()->SetRPM(rpm);
		vb = volt; amps = 0;
	}

	// state（Godot 座標）：位置3、速度3、四元數 x,y,z,w、機身角速度3
	// 回傳：同樣 13 個 ＋ [接地(0/1), 最大下沉速度, 總電流, 電池電壓, 平均轉速rad/s, 觸地瞬間下沉速度, 垂直負載G]
	PackedFloat64Array step(int n, const PackedFloat64Array &s, double thr, int64_t fail, double steer) {
		PackedFloat64Array out;
		if (!ex || s.size() < 13) return out;
		JSBSim::SetLogger(log);
		try {
			px = -s[2]; py = s[0]; pz = -s[1];
			v = { -s[5], s[3], -s[4] };
			q = { s[9], -s[8], s[6], -s[7] };
			w = { -s[12], s[10], -s[11] };
			bool same = true;
			for (int i = 3; i < 13; i++) same &= std::abs(s[i] - last[i]) < 1e-5;
			if (!same) push_state();
			double touch = 0, sink = 0, td = -1;
			for (int k = 0; k < n; k++) {
				V3 F, M;
				double spd = std::hypot(v.x, v.y);
				for (auto &h : wheels) {
					V3 r = q.rot(h.r);
					double d = (h.h + (pz + r.z)) * -h.n.z;              // 壓入深度（pz 向下為正）
					if (d <= 0) continue;
					V3 u = v + q.rot(w).cross(r);
					double vn = u.dot(h.n);
					if (td < 0) td = std::max(0.0, -vn);
					sink = std::max(sink, -vn); touch = 1;
					double N = std::clamp(gk * d * (1 + 12 * d) - (vn < 0 ? gc : gcr) * vn, 0.0, gmax);
					double st = h.steer * steer / (1 + std::pow(spd / 4.0, 2));
					V3 f = q.rot({ std::cos(st), std::sin(st), 0 });
					f = f - h.n * f.dot(h.n);
					double L = f.len();
					if (L < 1e-6) continue;
					f = f * (1 / L);
					V3 sd = f.cross(h.n);
					double Fs = -mu * N * std::tanh(u.dot(sd) / 0.25), Ff = -roll_mu * N * std::tanh(u.dot(f) / 0.08);
					V3 fw = h.n * N + sd * Fs + f * Ff;
					V3 fb = q.inv(fw);
					F = F + fb; M = M + h.r.cross(fb);
				}
				set_ext(F, M);
				power(thr, fail);
				V3 v0 = v;
				ex->Run();
				for (auto &l : lags) {
					double y = l.dst->getDoubleValue(), r = l.rate ? std::max(3.0, l.rate->getDoubleValue()) : 1.0;
					l.dst->setDoubleValue(y + (l.src->getDoubleValue() - y) * std::min(1.0, dt * l.k * r));
				}
				pull_state();
				px += 0.5 * (v0.x + v.x) * dt; py += 0.5 * (v0.y + v.y) * dt; pz += 0.5 * (v0.z + v.z) * dt;
				double wl = w.len();
				if (wl > 40.0) { w = w * (40.0 / wl); push_state(); }
			}
			double om = 0;
			for (int i = 0; i < ne; i++) om += ex->GetPropulsion()->GetEngine(i)->GetThruster()->GetRPM() / 9.549297 / ne;
			double r[20] = { py, -pz, -px, v.y, -v.z, -v.x, q.y, -q.z, -q.x, q.w, w.y, -w.z, -w.x, touch, sink, amps, vb, om, std::max(td, 0.0), 0 };
			for (int i = 0; i < 20; i++) out.push_back(r[i]);
			for (int i = 0; i < 13; i++) last[i] = r[i];
		} catch (const std::exception &e) { guard("step", e); out.clear(); }
		return out;
	}

	// 固定姿態與速度跑 n 步（配平用）：回傳機身加速度 前/右/下 與角加速度 p/q/r
	PackedFloat64Array hold(int n, const PackedFloat64Array &s, double thr) {
		PackedFloat64Array out;
		if (!ex || s.size() < 13) return out;
		JSBSim::SetLogger(log);
		try {
			v = { -s[5], s[3], -s[4] }; q = { s[9], -s[8], s[6], -s[7] }; w = { -s[12], s[10], -s[11] };
			set_ext({}, {});
			for (int k = 0; k < n; k++) {
				push_state(); power(thr, 0);
				std::vector<double> r0;
				for (int i = 0; i < ne; i++) r0.push_back(ex->GetPropulsion()->GetEngine(i)->GetThruster()->GetRPM());
				ex->Run();
				for (int i = 0; i < ne; i++) {                       // 配平時加速轉速收斂（馬達時間常數約 0.2～0.5 秒）
					auto *th = ex->GetPropulsion()->GetEngine(i)->GetThruster();
					th->SetRPM(std::max(0.0, r0[i] + (th->GetRPM() - r0[i]) * 15.0));
				}
				for (auto &l : lags) {
					double y = l.dst->getDoubleValue(), r = l.rate ? std::max(3.0, l.rate->getDoubleValue()) : 1.0;
					l.dst->setDoubleValue(y + (l.src->getDoubleValue() - y) * std::min(1.0, dt * l.k * r));
				}
			}
			push_state();
			auto A = ex->GetAccelerations();
			for (int i = 1; i <= 3; i++) out.push_back(A->GetUVWdot(i) * FT);
			for (int i = 1; i <= 3; i++) out.push_back(A->GetPQRdot(i));
			last[3] = 1e99;
		} catch (const std::exception &e) { guard("hold", e); out.clear(); }
		return out;
	}
};

static void init_ext(ModuleInitializationLevel l) { if (l == MODULE_INITIALIZATION_LEVEL_SCENE) GDREGISTER_CLASS(JsbFlight); }
static void done_ext(ModuleInitializationLevel) {}
extern "C" GDE_EXPORT GDExtensionBool rcjsb_init(GDExtensionInterfaceGetProcAddress p, const GDExtensionClassLibraryPtr lib, GDExtensionInitialization *r) {
	GDExtensionBinding::InitObject o(p, lib, r);
	o.register_initializer(init_ext); o.register_terminator(done_ext);
	o.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return o.init();
}
