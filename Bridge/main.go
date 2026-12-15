package main

/*
#include <stdlib.h>
*/
import "C"
import (
    "github.com/yetone/magpie/internal/gateway"
)

//export MPVersion
func MPVersion() *C.char {
    return C.CString("0.1.6530")
}

func newGateway() *gateway.Server { return gateway.New() }
func main() {}
