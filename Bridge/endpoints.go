package main

import (
	"github.com/yetone/magpie/internal/provider"
	"net/url"
	"strings"
)

type endpoint struct {
	ID     string   `json:"id"`
	Name   string   `json:"name"`
	Kind   string   `json:"kind"`
	Base   string   `json:"base"`
	Models []string `json:"models"`
	Off    bool     `json:"off"`
}

func summary(p provider.Provider) endpoint {
	v := endpoint{p.ID, p.Name, "chat", p.Chat, append([]string{}, p.Models...), p.Off}
	switch {
	case p.Anthropic != "":
		v.Kind, v.Base = "anthropic", p.Anthropic
	case p.Responses != "":
		v.Kind, v.Base = "responses", p.Responses
	case p.Gemini != "":
		v.Kind, v.Base = "gemini", p.Gemini
	}
	return v
}
func modify(c command) string {
	v := c.Item
	var p provider.Provider
	if v.ID != "" {
		found, err := provider.Find(v.ID)
		if err != nil || found == nil || found.Account != nil {
			return "找不到这个服务商。"
		}
		p = *found
	} else if c.Op != "save" {
		return "没有指定服务商。"
	}
	switch c.Op {
	case "delete":
		if provider.Delete(v.ID) != nil {
			return "无法删除服务商。"
		}
		return ""
	case "toggle":
		if provider.SetOff(v.ID, !p.Off) != nil {
			return "无法切换服务商。"
		}
		return ""
	}
	base := strings.TrimRight(strings.TrimSpace(v.Base), "/")
	u, err := url.Parse(base)
	if err != nil || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || (u.Scheme != "https" && !allowFixture(base)) {
		return "请填写有效的 HTTPS 接口地址，不要在地址中附加密钥。"
	}
	key := strings.TrimSpace(c.Key)
	if key == "" && (v.ID == "" || summary(p).Base != base || summary(p).Kind != v.Kind) {
		return "新建服务商或更改接口时，请重新输入 API Key。"
	}
	if strings.ContainsAny(key, "\r\n\x00") {
		return "API Key 中不能有换行。"
	}
	if key != "" {
		p.Key = key
	}
	p.Name = strings.TrimSpace(v.Name)
	if p.Name == "" || len(v.Models) == 0 {
		return "请填写名称和模型 ID。"
	}
	p.Chat, p.Anthropic, p.Gemini, p.Responses = "", "", "", ""
	switch v.Kind {
	case "chat":
		p.Chat = base
	case "responses":
		p.Responses = base
	case "anthropic":
		p.Anthropic = base
	case "gemini":
		p.Gemini = base
	default:
		return "不支持此协议。"
	}
	p.BaseAPI = v.Kind
	p.NoBalanceProbe = true
	p.ListOff = true
	p.Models = v.Models
	if v.ID == "" {
		_, err = provider.Add(p)
	} else {
		err = provider.SavePicks(p)
	}
	if err != nil {
		return "保存失败，请检查地址、模型 ID 和密钥是否已重复添加。"
	}
	return ""
}
