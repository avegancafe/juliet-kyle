# Sourced by every fish shell (via Juliet's initializers/extension.fish),
# before ~/.config/local/fish/config.fish.

# Transcribe the voice recorder: open Claude in auto mode running /slurp.
function slurp --description 'Open Claude in auto mode running /slurp'
    claude --permission-mode auto (string join " " /slurp $argv)
end
