package main

import "github.com/yetone/magpie/internal/usage"

type totals struct {
	Calls  int   `json:"calls"`
	Errors int   `json:"errors"`
	Input  int   `json:"input"`
	Output int   `json:"output"`
	Bars   []int `json:"bars"`
}

func stats(period string) totals {
	p := usage.Period(period)
	if p != usage.Month && p != usage.Week {
		p = usage.Today
	}
	s := usage.SummarizeTop(p, 0)
	t := totals{s.Calls, s.Errors, s.Input, s.Output, []int{}}
	for _, b := range s.Series {
		t.Bars = append(t.Bars, b.Calls)
	}
	return t
}
