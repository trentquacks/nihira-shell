package calc

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
	"unicode"
)

type Result struct {
	Parsed string `json:"parsed"`
	Value  string `json:"value"`
}

var unitRe = regexp.MustCompile(`(?i)^\s*([-+]?[0-9]*\.?[0-9]+)\s*([a-z°]+)\s+(?:to|in)\s+([a-z°]+)\s*$`)

// Eval evaluates arithmetic, percentage adjustments ("100 + 10%"), and common unit conversions.
func Eval(input string) (Result, error) {
	expr := strings.TrimSpace(input)
	if expr == "" {
		return Result{}, fmt.Errorf("empty expression")
	}

	if res, ok, err := tryUnitConvert(expr); ok {
		return res, err
	}

	p := &parser{src: expr}
	val, err := p.parseExpr()
	if err != nil {
		return Result{}, err
	}
	p.skipSpace()
	if p.pos < len(p.src) {
		return Result{}, fmt.Errorf("unexpected character %q", p.src[p.pos])
	}
	if math.IsNaN(val) || math.IsInf(val, 0) {
		return Result{}, fmt.Errorf("undefined result")
	}
	return Result{
		Parsed: expr + " =",
		Value:  formatNumber(val),
	}, nil
}

func tryUnitConvert(expr string) (Result, bool, error) {
	m := unitRe.FindStringSubmatch(expr)
	if m == nil {
		return Result{}, false, nil
	}
	n, err := strconv.ParseFloat(m[1], 64)
	if err != nil {
		return Result{}, true, err
	}
	from := strings.ToLower(m[2])
	to := strings.ToLower(m[3])

	// Temperature
	if from == "c" || from == "°c" || from == "celsius" {
		if to == "f" || to == "°f" || to == "fahrenheit" {
			return Result{Parsed: fmt.Sprintf("%s °C → °F", formatNumber(n)), Value: formatNumber(n*9/5+32) + " °F"}, true, nil
		}
		if to == "k" || to == "kelvin" {
			return Result{Parsed: fmt.Sprintf("%s °C → K", formatNumber(n)), Value: formatNumber(n+273.15) + " K"}, true, nil
		}
	}
	if from == "f" || from == "°f" || from == "fahrenheit" {
		if to == "c" || to == "°c" || to == "celsius" {
			return Result{Parsed: fmt.Sprintf("%s °F → °C", formatNumber(n)), Value: formatNumber((n-32)*5/9) + " °C"}, true, nil
		}
	}

	lengthToM := map[string]float64{
		"mm": 0.001, "cm": 0.01, "m": 1, "km": 1000,
		"in": 0.0254, "inch": 0.0254, "inches": 0.0254,
		"ft": 0.3048, "foot": 0.3048, "feet": 0.3048,
		"yd": 0.9144, "mi": 1609.344, "mile": 1609.344, "miles": 1609.344,
	}
	if f1, ok1 := lengthToM[from]; ok1 {
		if f2, ok2 := lengthToM[to]; ok2 {
			out := n * f1 / f2
			return Result{
				Parsed: fmt.Sprintf("%s %s → %s", formatNumber(n), from, to),
				Value:  formatNumber(out) + " " + to,
			}, true, nil
		}
	}

	massToG := map[string]float64{
		"mg": 0.001, "g": 1, "kg": 1000,
		"oz": 28.349523125, "lb": 453.59237, "lbs": 453.59237,
	}
	if f1, ok1 := massToG[from]; ok1 {
		if f2, ok2 := massToG[to]; ok2 {
			out := n * f1 / f2
			return Result{
				Parsed: fmt.Sprintf("%s %s → %s", formatNumber(n), from, to),
				Value:  formatNumber(out) + " " + to,
			}, true, nil
		}
	}

	return Result{}, false, nil
}

type parser struct {
	src string
	pos int
}

func (p *parser) skipSpace() {
	for p.pos < len(p.src) && unicode.IsSpace(rune(p.src[p.pos])) {
		p.pos++
	}
}

func (p *parser) peek() byte {
	p.skipSpace()
	if p.pos >= len(p.src) {
		return 0
	}
	return p.src[p.pos]
}

func (p *parser) parseExpr() (float64, error) {
	left, err := p.parseTerm()
	if err != nil {
		return 0, err
	}
	for {
		ch := p.peek()
		if ch != '+' && ch != '-' {
			break
		}
		p.pos++
		right, isPct, err := p.parseTermWithPercent()
		if err != nil {
			return 0, err
		}
		if isPct {
			right = left * (right / 100.0)
		}
		if ch == '+' {
			left += right
		} else {
			left -= right
		}
	}
	return left, nil
}

func (p *parser) parseTermWithPercent() (float64, bool, error) {
	val, err := p.parseTerm()
	if err != nil {
		return 0, false, err
	}
	if p.peek() == '%' {
		p.pos++
		return val, true, nil
	}
	return val, false, nil
}

func (p *parser) parseTerm() (float64, error) {
	left, err := p.parsePower()
	if err != nil {
		return 0, err
	}
	for {
		ch := p.peek()
		if ch != '*' && ch != '/' {
			break
		}
		p.pos++
		right, err := p.parsePower()
		if err != nil {
			return 0, err
		}
		if p.peek() == '%' {
			p.pos++
			right /= 100.0
		}
		if ch == '*' {
			left *= right
		} else {
			if right == 0 {
				return 0, fmt.Errorf("division by zero")
			}
			left /= right
		}
	}
	return left, nil
}

func (p *parser) parsePower() (float64, error) {
	base, err := p.parseUnary()
	if err != nil {
		return 0, err
	}
	if p.peek() == '^' {
		p.pos++
		exp, err := p.parsePower()
		if err != nil {
			return 0, err
		}
		return math.Pow(base, exp), nil
	}
	return base, nil
}

func (p *parser) parseUnary() (float64, error) {
	ch := p.peek()
	if ch == '-' {
		p.pos++
		v, err := p.parseUnary()
		return -v, err
	}
	if ch == '+' {
		p.pos++
		return p.parseUnary()
	}
	return p.parsePrimary()
}

func (p *parser) parsePrimary() (float64, error) {
	ch := p.peek()
	if ch == '(' {
		p.pos++
		v, err := p.parseExpr()
		if err != nil {
			return 0, err
		}
		if p.peek() != ')' {
			return 0, fmt.Errorf("missing ')'")
		}
		p.pos++
		return v, nil
	}

	if unicode.IsLetter(rune(ch)) {
		start := p.pos
		for p.pos < len(p.src) && (unicode.IsLetter(rune(p.src[p.pos])) || unicode.IsDigit(rune(p.src[p.pos]))) {
			p.pos++
		}
		ident := strings.ToLower(p.src[start:p.pos])
		switch ident {
		case "pi":
			return math.Pi, nil
		case "e":
			return math.E, nil
		}
		if p.peek() != '(' {
			return 0, fmt.Errorf("unknown identifier %q", ident)
		}
		p.pos++
		arg, err := p.parseExpr()
		if err != nil {
			return 0, err
		}
		if p.peek() != ')' {
			return 0, fmt.Errorf("missing ')' after %s", ident)
		}
		p.pos++
		switch ident {
		case "sqrt":
			return math.Sqrt(arg), nil
		case "abs":
			return math.Abs(arg), nil
		case "sin":
			return math.Sin(arg), nil
		case "cos":
			return math.Cos(arg), nil
		case "tan":
			return math.Tan(arg), nil
		case "ln":
			return math.Log(arg), nil
		case "log":
			return math.Log10(arg), nil
		default:
			return 0, fmt.Errorf("unknown function %q", ident)
		}
	}

	start := p.pos
	hasDot := false
	for p.pos < len(p.src) {
		c := p.src[p.pos]
		if c >= '0' && c <= '9' {
			p.pos++
		} else if c == '.' && !hasDot {
			hasDot = true
			p.pos++
		} else {
			break
		}
	}
	if start == p.pos {
		return 0, fmt.Errorf("expected number")
	}
	return strconv.ParseFloat(p.src[start:p.pos], 64)
}

func formatNumber(v float64) string {
	if math.Abs(v-math.Round(v)) < 1e-9 && math.Abs(v) < 1e15 {
		return strconv.FormatInt(int64(math.Round(v)), 10)
	}
	s := strconv.FormatFloat(v, 'f', 6, 64)
	s = strings.TrimRight(s, "0")
	s = strings.TrimRight(s, ".")
	return s
}
