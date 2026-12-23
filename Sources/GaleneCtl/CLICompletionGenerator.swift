// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum CLICompletionGenerator {
    static func script(for shell: CLIShell) -> String {
        switch shell {
        case .bash:
            #"complete -C 'galenectl __complete bash' galenectl"#
        case .zsh:
            #"""
            #compdef galenectl
            _galenectl() { local -a matches; matches=(${(f)"$(galenectl __complete zsh "$CURRENT" "${words[@]}")"}); (( $#matches )) && compadd -- $matches }
            if [[ $funcstack[1] == _galenectl ]]; then _galenectl "$@"; else compdef _galenectl galenectl; fi
            """#
        case .fish:
            #"complete -c galenectl -f -a '(galenectl __complete fish -- (commandline -xpc) "$(commandline -ct)")'"#
        case .nu:
            """
            def "nu-complete galenectl" [place: record] { ^galenectl __complete nu ...$place.command | lines }
            @complete "nu-complete galenectl"
            export extern galenectl [...args: string]
            """
        }
    }
}
