package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"encoding/json"
	"github.com/yetone/magpie/internal/gateway"
	"sync"
)

var serial sync.Mutex

//export MPRequest
func MPRequest(raw *C.char) (response *C.char) {
	serial.Lock()
	defer serial.Unlock()
	defer func() {
		if recover() != nil {
			response = C.CString(`{"error":"核心操作失败，请重新打开 App。"}`)
		}
	}()
	var in command
	var out result
	if json.Unmarshal([]byte(C.GoString(raw)), &in) != nil {
		out.Error = "参数有误"
	} else {
		out = run(in)
	}
	data, _ := json.Marshal(out)
	return C.CString(string(data))
}

func newGateway() *gateway.Server { return gateway.New() }
func main()                       {}
