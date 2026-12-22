package agent

// executorValidator is wired by the server to validate planner-chosen executor
// keys against enabled agents that are marked as task executors (plus the
// built-in worker). nil = validation disabled (tests / standalone).
var executorValidator func(string) bool

// SetExecutorValidator installs the server-side executor-key validator.
func SetExecutorValidator(fn func(string) bool) { executorValidator = fn }

func executorKeyValid(key string) bool {
	return executorValidator == nil || executorValidator(key)
}
