package main

// Production only accepts secure vendor endpoints. The simulator CI replaces
// this one file so it can talk to its own local, deterministic fake vendor.
func allowFixture(_ string) bool { return false }
