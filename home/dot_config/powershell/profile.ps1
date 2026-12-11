$env:PROJECT_HOME = Join-Path $HOME 'dev'
$env:EDITOR = 'code --wait'

function e {
    code @args
}

function cdev {
    Set-Location -LiteralPath $env:PROJECT_HOME
}
