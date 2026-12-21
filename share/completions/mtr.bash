# bash completion for mtr (MathType Revival). Works with the bash 3.2 that macOS ships.

_mtr() {
    local cur=${COMP_WORDS[COMP_CWORD]} word
    COMPREPLY=()
    if [ "$COMP_CWORD" -eq 1 ]; then
        while IFS= read -r word; do COMPREPLY+=("$word"); done \
            < <(compgen -W "render dump latex mathml help --version -h --help" -- "$cur")
        return
    fi
    case "${COMP_WORDS[1]}:$COMP_CWORD" in
        render:2 | render:3 | dump:2 | latex:2 | mathml:2)
            while IFS= read -r word; do COMPREPLY+=("$word"); done < <(compgen -f -- "$cur") ;;
    esac
}

complete -o filenames -F _mtr mtr
