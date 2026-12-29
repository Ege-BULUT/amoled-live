const int COUNT = 9;
// Which of the four plates each one is, so that no two alike lie side by side.
int kind_of(int i) { return (184357 >> (2 * i)) & 3; }
float size_of(int i) { return (0.225 + 0.115 * hash1(float(i) * 3.7 + 0.4)) * p_size * (view().x < view().y ? 1.25 : 1.0); }
