package calc

import "testing"

func TestEval(t *testing.T) {
	cases := []struct {
		in   string
		want string
	}{
		{"100 + 10%", "110"},
		{"200 - 25%", "150"},
		{"2 ^ 10", "1024"},
		{"sqrt(144) + 3 * 4", "24"},
		{"(15 + 5) / 4", "5"},
		{"10 km to miles", "6.213712 miles"},
		{"25 c to f", "77 °F"},
		{"100 lb to kg", "45.359237 kg"},
	}

	for _, tc := range cases {
		res, err := Eval(tc.in)
		if err != nil {
			t.Errorf("Eval(%q) error: %v", tc.in, err)
			continue
		}
		if res.Value != tc.want {
			t.Errorf("Eval(%q) = %q, want %q", tc.in, res.Value, tc.want)
		}
	}
}
