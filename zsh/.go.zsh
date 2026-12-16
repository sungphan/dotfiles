# Expand only bare personal repo names. "command go" bypasses this shortcut.
go() {
  if [[ $# == 3 && $1 == mod && $2 == init && $3 =~ '^[a-zA-Z0-9_][a-zA-Z0-9_-]*$' ]]; then
    local remote remotes prefix module="github.com/sungphan/$3"
    remotes=$(git remote 2>/dev/null) || remotes=''
    if [[ -n $remotes ]]; then
      if [[ $remotes == *$'\n'* ]]; then
        remotes=origin
      fi
      remote=$(git remote get-url -- "$remotes" 2>/dev/null) || {
        print -u2 'Multiple remotes without origin. Specify the full module path.'
        return 1
      }
      # Accept HTTPS and SSH clone URLs, without copying credentials to go.mod.
      if [[ $remote =~ '^(https?://|ssh://|git@)([^/@]+@)?([a-zA-Z0-9.-]+)(:[0-9]+/|[:/])([a-zA-Z0-9_./-]+)$' ]]; then
        if [[ ${match[3]} != *.* ]]; then
          print -u2 'Git host may be an SSH alias. Specify the public module path.'
          return 1
        fi
        module="${match[3]}/${match[5]%.git}"
      else
        print -u2 'Unsupported Git remote. Specify the full module path.'
        return 1
      fi
      prefix=$(git rev-parse --show-prefix) || return 1
      if [[ -n $prefix ]]; then
        module="${module}/${prefix%/}"
      fi
      if [[ ${module:t} != "$3" ]]; then
        print -u2 'Name differs from Git remote. Specify the full path or use command go mod init.'
        return 1
      fi
    fi
    set -- mod init "$module"
  fi
  command go "$@"
}
alias gor='go run .'
alias gob='go build -o bin/ ./...'
alias got='go test ./...'
alias gotidy='go mod tidy'
alias govet='go vet ./...'
alias gorace='go test -race ./...'
alias gocov='go test -cover ./...'
alias gocheck='go vet ./... && go test ./...'
