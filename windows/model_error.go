package main

import (
	"encoding/json"
	"fmt"
	"strings"
)

type ModelHTTPError struct {
	Status            int
	Code              string
	UnsupportedTools  bool
	SuggestedProtocol string
}

func (e *ModelHTTPError) Error() string {
	why := "服务未接受本次请求"
	switch e.Status {
	case 401:
		why = "密钥无效或已失效，请核对所选服务商"
	case 402:
		why = "账户余额不足"
	case 403:
		why = "当前密钥没有所选模型或接口的访问权限"
	case 404:
		why = "模型或接口地址不可用，请刷新目录后重选"
	case 429:
		why = "速率或用量受限，请稍后再试"
	case 500, 502, 503, 504:
		why = "服务商暂时不可用，请稍后重试"
	}
	return fmt.Sprintf("HTTP %d · %s", e.Status, why)
}
func modelError(status int, body []byte) error {
	var v struct {
		Error struct{ Code, Type, Param, Message string }
	}
	json.Unmarshal(body, &v)
	why := strings.ToLower(v.Error.Message + " " + v.Error.Param)
	suggested := ""
	if status == 400 || status == 404 || status == 422 {
		if strings.Contains(why, "responses") && (strings.Contains(why, "only") || strings.Contains(why, "requires")) {
			suggested = "responses"
		} else if strings.Contains(why, "responses") && (strings.Contains(why, "unsupported") || strings.Contains(why, "not support")) {
			suggested = "chat"
		}
	}
	return &ModelHTTPError{Status: status, Code: v.Error.Code, SuggestedProtocol: suggested, UnsupportedTools: (status == 400 || status == 404 || status == 422) && strings.Contains(why, "tool")}
}

type ToolArgumentsError struct{}

func (*ToolArgumentsError) Error() string {
	return "模型没有完整返回工具参数，请重试；没有执行这次操作"
}
