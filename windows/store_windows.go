package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
)

type Vault map[string]string

func scope(provider, endpoint string) string {
	if provider != "自定义" && provider != "Ollama" && provider != "Azure" {
		return provider
	}
	return fmt.Sprintf("%s:%x", provider, sha256.Sum256([]byte(endpoint)))
}
func (v Vault) read(provider, endpoint string) (string, error) {
	sealed := v[scope(provider, endpoint)]
	if sealed == "" {
		return "", nil
	}
	return protect(sealed, false)
}
func (v Vault) list() []string {
	keys := []string{}
	for k := range v {
		keys = append(keys, k)
	}
	return keys
}
func (v Vault) set(provider, endpoint, value string) error {
	sealed, e := protect(value, true)
	if e != nil {
		return e
	}
	return v.update(scope(provider, endpoint), sealed)
}
func (v Vault) remove(provider, endpoint string) error {
	return v.update(scope(provider, endpoint), "")
}
func (v Vault) update(k, value string) error {
	next := Vault{}
	for name, old := range v {
		next[name] = old
	}
	if value == "" {
		delete(next, k)
	} else {
		next[k] = value
	}
	bytes, e := json.Marshal(next)
	if e != nil {
		return e
	}
	if e = atomicWrite(filepath.Join(dir, "vault.dat"), bytes); e != nil {
		return e
	}
	if value == "" {
		delete(v, k)
	} else {
		v[k] = value
	}
	return nil
}
func loadWorkspace() error {
	keyStore = Vault{}
	bytes, e := os.ReadFile(filepath.Join(dir, "vault.dat"))
	if e == nil {
		if err := json.Unmarshal(bytes, &keyStore); err != nil {
			return err
		}
	} else if !os.IsNotExist(e) {
		return e
	}
	b, e := os.ReadFile(filepath.Join(dir, "workspace-v3.json"))
	if os.IsNotExist(e) {
		legacy, err := load(filepath.Join(dir, "plan.json"))
		if err != nil {
			return err
		}
		data = legacy
		if legacy.ProtectedKey != "" && keyStore[legacy.Provider] == "" {
			if err = keyStore.update(legacy.Provider, legacy.ProtectedKey); err != nil {
				return err
			}
		}
		return nil
	}
	if e != nil {
		return e
	}
	if prefs, e = validateWorkspace(b); e != nil {
		return e
	}
	lastDoc = b
	return nil
}
