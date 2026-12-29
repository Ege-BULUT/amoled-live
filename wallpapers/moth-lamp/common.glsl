const int MOTHS = 13;
vec2 lamp_home() { return view().x > 1.2 ? vec2(0.52, 0.18) : vec2(0.12, 0.35); }
float span(int i) { return (0.1 + 0.15 * pow(hash1(float(i) + 21.0), 1.6)) * p_size; }
