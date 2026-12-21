param([switch]$Auto, [switch]$Vigiar, [switch]$Boasvindas, [switch]$Reiniciando, [switch]$PeloPowerShell, [switch]$Desinstalar)

$script:Versao = '2.18.0'

# O que mudou nesta versão (aparece para a pessoa depois que o programa se atualiza).
# Frases curtas, em palavras simples. Troque a cada versão nova.
$script:Novidades = @(
    'A janela não trava mais quando o Windows demora para responder sobre a impressora.'
    'Se o serviço de impressão do Windows ficar sem responder, o conserto o reinicia sozinho.'
)

# ============================================================
#   CONSERTAR IMPRESSORA
#   Janela amigável que reconecta a impressora, instala,
#   atualiza drivers e vigia tudo em segundo plano.
# ============================================================

$ErrorActionPreference = 'SilentlyContinue'

# --- Precisa rodar como administrador -----------------------
$ehAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $ehAdmin) {
    $argsExtra = ''
    if ($Auto)   { $argsExtra = ' -Auto' }
    if ($Vigiar) { $argsExtra = ' -Vigiar' }
    if ($Boasvindas) { $argsExtra += ' -Boasvindas' }
    if ($Reiniciando) { $argsExtra += ' -Reiniciando' }
    if ($Desinstalar) { $argsExtra += ' -Desinstalar' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy RemoteSigned -File `"$PSCommandPath`"$argsExtra"
    exit
}

$script:Caminho = $PSCommandPath
if ($Vigiar) { $Auto = $true }   # o vigia trabalha em silêncio

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic

# A identidade própria na barra de tarefas e nos avisos (nome e ícone) é feita pelo Consertar Impressora.exe.

$PastaConfig  = Join-Path $env:ProgramData 'ConsertarImpressora'
$ArqHistorico = Join-Path $PastaConfig 'historico.txt'
$ArqPrincipal = Join-Path $PastaConfig 'impressora-principal.txt'
$ArqEnderecos = Join-Path $PastaConfig 'enderecos.txt'
$NomeTarefa   = 'Consertar Impressora (automatico)'
New-Item -ItemType Directory -Path $PastaConfig -Force | Out-Null
$ArqInstalado = Join-Path $PastaConfig 'ConsertarImpressora.ps1'

# --- Atualização automática ---------------------------------
$script:EnderecoAtualizacao = 'https://raw.githubusercontent.com/alysonboasorte2-hub/consertar-impressora/main'
$script:ChaveModulo   = 'sR66HHwOpMBvdLro1dh2jQeRXzm31IVUYTVi3RL2uJEXvGqKpIvIScO6VRMba92SubgKQMDFBZeRVlHwZnDgDHw46qPkpCAzZ9PaB80RzLr0bUikj+wDB5/d+lAkjarvRlJN19YTK3jG/TCBx6KCrQMsimYxNh+pBJV034bPYqvZ+3fSANqNHRZFXX4fK3gXcIAnDSFEC76iRSizEMmvKDJULi27izltukGIrskskIESKt/p7eGHmaroAwCD2VN2B6qfdaEK09194uwO6HXQcBgqMN/DG6acQ3MMOOeF9s6FRnWiKjN5ax9g/+Hvuba+AY+FiEdKYwF8DyGZfeYk/3ooimosK+sDYFVI0BFkUTZte3OfhLG68doUP9lMoHbbnSqnFwElB2xtfOY7CDvvoD9BbP8qVqiHDE6gO6eWxPbxxXzmqEiRxDeUjk8cAYQN2I3mvTvPs9Drvq4wzSRw3521gKBqrctiXBC9id5tocgz+bz8BP+WeIBXB6KMO9BT'
$script:ChaveExpoente = 'AQAB'

# Só administradores podem mexer na pasta do programa (o vigia roda como administrador)
function Pasta-Esta-Protegida {
    try {
        $regras = [System.IO.Directory]::GetAccessControl($PastaConfig).GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])
        $escrita = [System.Security.AccessControl.FileSystemRights]'WriteData, AppendData, WriteExtendedAttributes, WriteAttributes, DeleteSubdirectoriesAndFiles, Delete, ChangePermissions, TakeOwnership'
        foreach ($r in $regras) {
            $sid = $r.IdentityReference.Value
            if ($r.AccessControlType -eq 'Allow' -and $sid -notin 'S-1-5-32-544', 'S-1-5-18' -and ($r.FileSystemRights -band $escrita)) { return $false }
        }
        return $true
    } catch { return $false }
}

function Proteger-Pasta {
    if (Pasta-Esta-Protegida) { return }
    icacls.exe "$PastaConfig" /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q | Out-Null
    icacls.exe "$PastaConfig\*" /reset /T /C /Q | Out-Null
}
Proteger-Pasta

function Versao-De-Arquivo($arq) {
    if (-not (Test-Path -LiteralPath $arq)) { return [version]'0.0.0' }
    $m = Select-String -LiteralPath $arq -Pattern "^\`$script:Versao = '([\d.]+)'" | Select-Object -First 1
    if ($m) { return [version]$m.Matches[0].Groups[1].Value }
    return [version]'0.0.0'
}

# Guarda esta versão na pasta do programa, mas nunca troca uma versão mais nova por uma mais velha
function Copiar-Para-Config {
    if ($script:Caminho -eq $ArqInstalado) { return }
    if ([version]$script:Versao -ge (Versao-De-Arquivo $ArqInstalado)) {
        Copy-Item -Path $script:Caminho -Destination $ArqInstalado -Force
    }
    $ico = Join-Path (Split-Path $script:Caminho) 'icone.ico'
    if (Test-Path $ico) { Copy-Item -Path $ico -Destination $PastaConfig -Force }
}

# Cópia do "Consertar Impressora.exe" que o vigia usa para iniciar com o Windows.
# Ela só é criada quando a pessoa liga o vigia.
$script:ExePrograma = Join-Path $PastaConfig 'Consertar Impressora.exe'
# O .exe que abriu o programa agora (ele avisa pela variável CONSERTAR_IMPRESSORA_EXE)
$script:ExeQueAbriu = $env:CONSERTAR_IMPRESSORA_EXE
function Registrar-Cedo($t) { Add-Content -Path (Join-Path $PastaConfig 'historico.txt') -Value ('{0:dd/MM/yyyy HH:mm}  {1}' -f (Get-Date), $t) }

# Abre o programa de novo (janela, vigia...) pelo "Consertar Impressora.exe" ou, sem ele, pelo PowerShell
function Iniciar-Programa([string]$argumentos = '') {
    $exe = $null
    if (Test-Path -LiteralPath $script:ExePrograma) { $exe = $script:ExePrograma }
    elseif ($script:ExeQueAbriu -and (Test-Path -LiteralPath $script:ExeQueAbriu)) { $exe = $script:ExeQueAbriu }
    if ($exe) {
        if ($argumentos.Trim()) { Start-Process -FilePath $exe -ArgumentList $argumentos.Trim() }
        else { Start-Process -FilePath $exe }
    } else {
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy RemoteSigned -File `"$ArqInstalado`" $argumentos"
    }
}

# ============================================================
#   VOLTA SOZINHO PARA A ÚLTIMA VERSÃO ESTÁVEL
#   Se uma versão nova não conseguir abrir, na próxima tentativa
#   o programa volta para a última versão que funcionou.
# ============================================================
$ArqEstavel    = Join-Path $PastaConfig 'ConsertarImpressora.estavel.ps1'   # cópia da última versão que abriu bem
$ArqTentativa  = Join-Path $PastaConfig 'abrindo.txt'                      # versão que está tentando abrir
$ArqDefeito    = Join-Path $PastaConfig 'versao-com-defeito.txt'           # versão que não abriu (não é baixada de novo)
$ArqVoltou     = Join-Path $PastaConfig 'voltou-para-estavel.txt'
$script:Iniciou = $false

# Chamado quando o programa terminou de abrir: esta versão passa a ser a estável
function Marcar-Estavel {
    if ($script:Iniciou) { return }
    $script:Iniciou = $true
    Remove-Item -LiteralPath $ArqTentativa -Force -ErrorAction SilentlyContinue
    try {
        if ((Versao-De-Arquivo $ArqEstavel) -lt [version]$script:Versao -and (Test-Path -LiteralPath $script:Caminho)) {
            Copy-Item -LiteralPath $script:Caminho -Destination $ArqEstavel -Force
        }
    } catch { }
}

function Conferir-Abertura {
    if ($Desinstalar) { return }
    $estavel = Versao-De-Arquivo $ArqEstavel
    $minha = [version]$script:Versao
    if ($estavel -ge $minha) { return }                    # esta versão já abriu bem antes
    $defeito = $null
    if (Test-Path $ArqDefeito) { $defeito = "$(Get-Content $ArqDefeito -Raw)".Trim() }
    # A tentativa anterior desta mesma versão começou há mais de 1 minuto e não terminou de abrir: deu erro
    $falhou = $false
    if (Test-Path $ArqTentativa) {
        $partes = "$(Get-Content $ArqTentativa -Raw)".Trim() -split "`t"
        if ($partes[0] -eq $script:Versao -and $partes.Count -ge 2) {
            try { $falhou = ((Get-Date) - [datetime]::FromBinary([long]$partes[1])).TotalSeconds -gt 60 } catch { }
        }
    }
    if ($falhou -and $estavel -gt [version]'0.0.0' -and $defeito -ne $script:Versao) {
        try {
            Registrar-Cedo "A versão $($script:Versao) não conseguiu abrir. Voltando para a versão estável $estavel."
            Set-Content -Path $ArqDefeito -Value $script:Versao
            Set-Content -Path $ArqVoltou -Value "$($script:Versao)`t$estavel"
            Copy-Item -LiteralPath $ArqEstavel -Destination $ArqInstalado -Force
            Remove-Item -LiteralPath $ArqTentativa -Force -ErrorAction SilentlyContinue
            $argumentos = ''
            if ($Vigiar) { $argumentos = '-Vigiar' } elseif ($Auto) { $argumentos = '-Auto' }
            Iniciar-Programa $argumentos
            exit
        } catch { }
    }
    Set-Content -Path $ArqTentativa -Value "$($script:Versao)`t$((Get-Date).ToBinary())"
}
Conferir-Abertura

# Mensagem de que o programa voltou para a versão anterior (mostrada uma vez)
function Aviso-Voltou {
    if (-not (Test-Path $ArqVoltou)) { return $null }
    $partes = "$(Get-Content $ArqVoltou -Raw)".Trim() -split "`t"
    Remove-Item -LiteralPath $ArqVoltou -Force -ErrorAction SilentlyContinue
    return "A versão $($partes[0]) apresentou um problema ao abrir. Voltei sozinho para a versão $($partes[1]), que funciona bem."
}

# Processos do próprio programa (pelo .exe ou pelo PowerShell das versões antigas)
function Processos-Do-Programa {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='Consertar Impressora.exe'" |
        Where-Object { $_.ProcessId -ne $PID -and ($_.Name -eq 'Consertar Impressora.exe' -or $_.CommandLine -like '*ConsertarImpressora.ps1*') }
}

# Versões antigas criavam atalhos na Área de Trabalho e no menu Iniciar, e uma cópia escondida do programa.
# O programa não cria atalhos: apaga os que as versões antigas deixaram (só os que apontam para aquela cópia).
function Remover-Atalhos-Antigos {
    try {
        $pastaAntiga = Join-Path $env:LOCALAPPDATA 'ConsertarImpressora\programa'
        $lugares = @(
            [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'),
            [Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms'))
        foreach ($lugar in $lugares) {
            if (-not $lugar) { continue }
            $atalho = Join-Path $lugar 'Consertar Impressora.lnk'
            if (-not (Test-Path -LiteralPath $atalho)) { continue }
            Remove-Item -LiteralPath $atalho -Force
            Registrar-Cedo "Atalho removido: $atalho"
        }
        # Restos "Consertar Impressora.exe.velho" que as versões antigas deixavam ao se atualizar
        $pastasVelho = $lugares + @((Join-Path $env:USERPROFILE 'Downloads'), [Environment]::GetFolderPath('MyDocuments'),
            (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'ConsertarImpressora'))
        foreach ($pasta in $pastasVelho) {
            if (-not $pasta) { continue }
            $velho = Join-Path $pasta 'Consertar Impressora.exe.velho'
            if (Test-Path -LiteralPath $velho) { Remove-Item -LiteralPath $velho -Force -ErrorAction SilentlyContinue }
        }
        if (Test-Path -LiteralPath $pastaAntiga) { Remove-Item -LiteralPath $pastaAntiga -Recurse -Force -ErrorAction SilentlyContinue }
    } catch { }
}

if (-not $Auto) { Remover-Atalhos-Antigos }

# O programa roda no PowerShell do Windows, aberto pelo "Consertar Impressora.exe" (que passa -PeloPowerShell).
# Versões antigas rodavam o PowerShell escondido dentro do .exe; isso não é mais feito.

# Se já existe uma versão mais nova instalada (baixada pela atualização), passa a vez para ela
if ($script:Caminho -ne $ArqInstalado -and (Versao-De-Arquivo $ArqInstalado) -gt [version]$script:Versao) {
    $argsNovos = ''
    if ($Auto -and -not $Vigiar) { $argsNovos = ' -Auto' }
    if ($Vigiar) { $argsNovos = ' -Vigiar' }
    if ($Boasvindas) { $argsNovos += ' -Boasvindas' }
    if ($Desinstalar) { $argsNovos += ' -Desinstalar' }
    Iniciar-Programa $argsNovos
    exit
}

function Assinatura-Valida([byte[]]$dados, [byte[]]$assinatura) {
    $par = New-Object System.Security.Cryptography.RSAParameters
    $par.Modulus = [Convert]::FromBase64String($script:ChaveModulo)
    $par.Exponent = [Convert]::FromBase64String($script:ChaveExpoente)
    try {
        $rsa = New-Object System.Security.Cryptography.RSACng
        $rsa.ImportParameters($par)
        return $rsa.VerifyData($dados, $assinatura, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } catch {
        try {
            $csp = New-Object System.Security.Cryptography.RSACryptoServiceProvider
            $csp.ImportParameters($par)
            return $csp.VerifyData($dados, 'SHA256', $assinatura)
        } catch { return $false }
    }
}

# Procura versão nova na internet. Devolve a versão instalada, ou $null se não houve atualização.
function Procurar-Atualizacao {
    $script:FalhaAtualizacao = $false
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $web = New-Object System.Net.WebClient
        $web.Headers.Add('User-Agent', 'ConsertarImpressora')
        $quebra = '?x=' + (Get-Date).Ticks
        $remota = [version](($web.DownloadString("$script:EnderecoAtualizacao/versao.txt$quebra")).Trim())
        $instalada = Versao-De-Arquivo $ArqInstalado
        $minha = [version]$script:Versao
        if ($instalada -lt $minha) { $instalada = $minha }
        if ($remota -le $instalada) { return $null }
        if ((Test-Path $ArqDefeito) -and "$(Get-Content $ArqDefeito -Raw)".Trim() -eq "$remota") { return $null }   # essa não abriu: espera a próxima

        $dados = $web.DownloadData("$script:EnderecoAtualizacao/ConsertarImpressora.ps1$quebra")
        $assinatura = [Convert]::FromBase64String(($web.DownloadString("$script:EnderecoAtualizacao/ConsertarImpressora.ps1.sig$quebra")).Trim())
        if (-not (Assinatura-Valida $dados $assinatura)) {
            Registrar "ATUALIZAÇÃO RECUSADA: a versão $remota não tem a assinatura certa."
            return $null
        }
        $temp = "$ArqInstalado.novo"
        [IO.File]::WriteAllBytes($temp, $dados)
        if ((Versao-De-Arquivo $temp) -ne $remota) { Remove-Item $temp -Force; Registrar 'ATUALIZAÇÃO RECUSADA: versão diferente da anunciada.'; return $null }
        # Proteção extra: só instala se o programa novo não tiver nenhum erro de escrita
        $tokens = $null; $erros = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($temp, [ref]$tokens, [ref]$erros)
        if (@($erros).Count -gt 0) { Remove-Item $temp -Force; Registrar "ATUALIZAÇÃO RECUSADA: a versão $remota tem um erro."; return $null }
        Move-Item -Path $temp -Destination $ArqInstalado -Force
        Registrar "Atualizado para a versão $remota"
        return $remota
    } catch {
        $script:FalhaAtualizacao = $true
        return $null
    }
}

$script:Form = $null
$script:Log = $null
$script:RedeCache = $null
$script:Modelos = @{}

# --- Cores pastel -------------------------------------------
function Cor($r, $g, $b) { [System.Drawing.Color]::FromArgb($r, $g, $b) }
$script:Cor = @{
    Fundo    = Cor 255 250 252
    Topo     = Cor 250 228 239
    Texto    = Cor 74 59 82
    Suave    = Cor 130 118 138
    Menta    = Cor 205 239 227
    Lavanda  = Cor 228 221 248
    Pessego  = Cor 255 226 204
    Ceu      = Cor 214 234 248
    Amarelo  = Cor 255 243 196
    Rosa     = Cor 249 212 228
    Cinza    = Cor 236 232 238
    Branco   = Cor 255 255 255
    Verde    = Cor 46 139 98
    Laranja  = Cor 196 120 32
    Vermelho = Cor 196 64 92
    Roxo     = Cor 150 90 190
    FaixaOk  = Cor 157 226 196
    FaixaRuim = Cor 246 170 196
    Bloco    = $null       # visual fofo: cada botão tem a sua cor
    Destaque = $null
}

# --- Dois visuais: "fofo" (colorido, tons pastéis) e "profissional" (sóbrio) ---
$ArqVisual = Join-Path $PastaConfig 'visual.txt'
$script:CoresFofo = $script:Cor.Clone()
$script:CoresProfissional = @{
    Fundo    = Cor 244 246 249
    Topo     = Cor 255 255 255
    Texto    = Cor 32 41 54
    Suave    = Cor 96 108 122
    Menta    = Cor 222 242 232
    Lavanda  = Cor 232 236 244
    Pessego  = Cor 232 236 244
    Ceu      = Cor 232 236 244
    Amarelo  = Cor 250 243 222
    Rosa     = Cor 251 228 228
    Cinza    = Cor 228 232 238
    Branco   = Cor 255 255 255
    Verde    = Cor 22 128 72
    Laranja  = Cor 180 100 20
    Vermelho = Cor 190 40 50
    Roxo     = Cor 24 90 170
    FaixaOk  = Cor 22 128 72
    FaixaRuim = Cor 190 40 50
    Bloco    = Cor 255 255 255
    Destaque = Cor 24 90 170
}
function Aplicar-Visual($qual) {
    $script:Visual = 'fofo'
    $base = $script:CoresFofo
    if ($qual -eq 'profissional') { $script:Visual = 'profissional'; $base = $script:CoresProfissional }
    foreach ($k in @($base.Keys)) { $script:Cor[$k] = $base[$k] }
}
function Visual-Profissional { return ($script:Visual -eq 'profissional') }
$visualSalvo = 'fofo'
if (Test-Path $ArqVisual) { $visualSalvo = "$(Get-Content $ArqVisual -Raw -ErrorAction SilentlyContinue)".Trim() }
Aplicar-Visual $visualSalvo

# Ícones de traço fino do próprio Windows para o visual profissional (no lugar dos emojis coloridos)
$script:Glifos = @{
    '🖨' = [char]0xE749; '✨' = [char]0xE771; '🎨' = [char]0xE790; '📄' = [char]0xE8A5; '➕' = [char]0xE710
    '⚙' = [char]0xE713; '📋' = [char]0xE9D5; '📖' = [char]0xE81C; '⭐' = [char]0xE734; '📶' = [char]0xE701
    '📌' = [char]0xE718; '🩺' = [char]0xE9D9; '👀' = [char]0xE890; '🔄' = [char]0xE72C; '🛠' = [char]0xE90F
    '⬇' = [char]0xE896; '🗑' = [char]0xE74D; '✏' = [char]0xE70F; '💼' = [char]0xE821; '🌸' = [char]0xE790
}
$script:TemIconesWindows = $null
function Tem-Icones-Windows {
    if ($null -eq $script:TemIconesWindows) {
        $script:TemIconesWindows = $false
        try { $script:TemIconesWindows = [bool](@((New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }) -contains 'Segoe MDL2 Assets') } catch { }
    }
    return $script:TemIconesWindows
}

# --- Letras: uma família e uma escala só, para tudo ficar fácil de ler ---
$script:Tam = @{
    Titulo   = 20     # nome do programa
    Secao    = 14     # títulos de área e das janelinhas
    Destaque = 16     # botão principal
    Bloco    = 13     # botões grandes
    Corpo    = 10.5   # textos em geral
    Detalhe  = 10     # informações pequenas (nunca menos que isso)
}
function Fonte($tamanho, [switch]$Negrito) {
    $estilo = [System.Drawing.FontStyle]::Regular
    if ($Negrito) { $estilo = [System.Drawing.FontStyle]::Bold }
    return New-Object System.Drawing.Font('Segoe UI', [single]$tamanho, $estilo)
}

# ============================================================
#   MENSAGENS (vão para a janela e para o histórico)
# ============================================================
function Registrar($t) { Add-Content -Path $ArqHistorico -Value ('{0:dd/MM/yyyy HH:mm}  {1}' -f (Get-Date), $t) }

function Respirar { if ($script:Form) { [System.Windows.Forms.Application]::DoEvents() } }

function Escrever($texto, $cor, [switch]$Negrito) {
    if (-not $script:Log) { return }
    $script:Log.SelectionStart = $script:Log.TextLength
    $script:Log.SelectionLength = 0
    $script:Log.SelectionColor = $cor
    if ($Negrito) { $script:Log.SelectionFont = Fonte $script:Tam.Corpo -Negrito }
    else { $script:Log.SelectionFont = Fonte $script:Tam.Corpo }
    $script:Log.AppendText("$texto`r`n")
    $script:Log.ScrollToCaret()
    Respirar
}

function Titulo($t) { Escrever $t $script:Cor.Roxo -Negrito }
function Ok($t)     { Registrar "OK: $t";    Escrever "✓  $t" $script:Cor.Verde }
function Aviso($t)  { Registrar "AVISO: $t"; Escrever "!  $t" $script:Cor.Laranja }
function Erro($t)   { Registrar "ERRO: $t";  Escrever "✗  $t" $script:Cor.Vermelho }
function Info($t)   { Escrever "     $t" $script:Cor.Suave }

# --- Perguntas em janelinhas --------------------------------
function Perguntar($msg, [switch]$PadraoNao) {
    if (-not $script:Form) { return $false }
    if ($PadraoNao) { $r = [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'Consertar Impressora', 'YesNo', 'Warning', 'Button2') }
    else { $r = [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'Consertar Impressora', 'YesNo', 'Question') }
    return ($r -eq 'Yes')
}

function Avisar($msg) {
    if ($script:Form) { [void][System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'Consertar Impressora', 'OK', 'Information') }
}

function Pedir-Texto($msg, $padrao = '') {
    if (-not $script:Form) { return '' }
    return [Microsoft.VisualBasic.Interaction]::InputBox($msg, 'Consertar Impressora', $padrao)
}

# Altura que um texto ocupa numa largura (quebrando linhas), para nada ficar cortado
function Altura-Texto($texto, $fonte, $largura) {
    $flags = [System.Windows.Forms.TextFormatFlags]::WordBreak
    $tam = [System.Windows.Forms.TextRenderer]::MeasureText("$texto", $fonte, (New-Object System.Drawing.Size($largura, 0)), $flags)
    return [int]$tam.Height + 4
}

function Escolher($titulo, $itens, $textoBotao = 'Escolher', $textoVoltar = 'Cancelar') {
    if (-not $script:Form) { return -1 }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Consertar Impressora'
    $f.ClientSize = New-Object System.Drawing.Size(520, 360)
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.BackColor = $script:Cor.Fundo
    $f.Font = Fonte $script:Tam.Corpo
    $f.Icon = $script:Form.Icon

    $l = New-Object System.Windows.Forms.Label
    $l.Text = $titulo; $l.AutoSize = $false
    $l.Font = Fonte $script:Tam.Secao -Negrito
    $altTitulo = Altura-Texto $titulo $l.Font 484
    $l.Location = New-Object System.Drawing.Point(18, 14); $l.Size = New-Object System.Drawing.Size(484, $altTitulo)
    $l.ForeColor = $script:Cor.Texto
    $f.Controls.Add($l)

    $yLista = 14 + $altTitulo + 10
    $lb = New-Object System.Windows.Forms.ListBox
    $lb.IntegralHeight = $false
    $lb.Location = New-Object System.Drawing.Point(18, $yLista); $lb.Size = New-Object System.Drawing.Size(484, 226)
    $lb.Font = Fonte $script:Tam.Corpo
    $lb.BorderStyle = 'FixedSingle'
    $lb.ForeColor = $script:Cor.Texto
    foreach ($i in $itens) { [void]$lb.Items.Add("$i") }
    if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 }
    $lb.add_DoubleClick({ $this.FindForm().DialogResult = 'OK' })
    $f.Controls.Add($lb)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = $textoBotao; $ok.DialogResult = 'OK'
    $yBotoes = $yLista + 226 + 14
    $f.ClientSize = New-Object System.Drawing.Size(520, ($yBotoes + 56))
    $ok.Location = New-Object System.Drawing.Point(262, $yBotoes); $ok.Size = New-Object System.Drawing.Size(130, 40)
    $ok.FlatStyle = 'Flat'; $ok.FlatAppearance.BorderSize = 0; $ok.BackColor = $script:Cor.Menta; $ok.ForeColor = $script:Cor.Texto
    $ok.Font = Fonte $script:Tam.Corpo -Negrito
    $f.Controls.Add($ok)

    $cancelar = New-Object System.Windows.Forms.Button
    $cancelar.Text = $textoVoltar; $cancelar.DialogResult = 'Cancel'
    $cancelar.Location = New-Object System.Drawing.Point(402, $yBotoes); $cancelar.Size = New-Object System.Drawing.Size(100, 40)
    $cancelar.FlatStyle = 'Flat'; $cancelar.FlatAppearance.BorderSize = 0; $cancelar.BackColor = $script:Cor.Cinza; $cancelar.ForeColor = $script:Cor.Texto
    $f.Controls.Add($cancelar)

    $f.AcceptButton = $ok; $f.CancelButton = $cancelar
    $r = $f.ShowDialog($script:Form)
    $idx = $lb.SelectedIndex
    $f.Dispose()
    if ($r -eq 'OK') { return $idx }
    return -1
}

# ============================================================
#   AJUDANTES
# ============================================================
# As consultas ao Windows sobre impressoras rodam por trás: quando a impressora some da rede,
# o Windows pode demorar muito para responder, e a janela não pode travar enquanto isso.
function Get-Impressoras {
    @(Em-Segundo-Plano {
        Get-Printer | Where-Object { $_.Name -notmatch 'PDF|XPS|OneNote|Fax|Send To|Enviar para' }
    } -Limite 60 | Where-Object { $_ })
}

function Get-Cim($nome) {
    $r = @(Em-Segundo-Plano {
        param($nome)
        $n = $nome -replace '\\', '\\' -replace "'", "\'"
        $r = Get-CimInstance Win32_Printer -Filter "Name='$n'"
        if (-not $r) { $r = Get-CimInstance Win32_Printer | Where-Object { $_.Name -eq $nome } }
        $r
    } @($nome) -Limite 60 | Where-Object { $_ })
    if ($r.Count -gt 0) { return $r[0] }
    return $null
}

function Impressora-Padrao-Cim {
    @(Em-Segundo-Plano {
        Get-CimInstance Win32_Printer | Where-Object { $_.Default -and $_.Name -notmatch 'PDF|XPS|OneNote|Fax|Send To|Enviar para' } | Select-Object -First 1
    } -Limite 60 | Where-Object { $_ }) | Select-Object -First 1
}

function Padrao-Qualquer-Cim {
    @(Em-Segundo-Plano {
        Get-CimInstance Win32_Printer | Where-Object { $_.Default } | Select-Object -First 1
    } -Limite 60 | Where-Object { $_ }) | Select-Object -First 1
}

function Fila-De($nome) {
    @(Em-Segundo-Plano {
        param($nome)
        Get-PrintJob -PrinterName $nome -ErrorAction Ignore
    } @($nome) -Limite 30 | Where-Object { $_ })
}

function Apagar-Documentos($docs) {
    $docs = @($docs | Where-Object { $_ })
    if ($docs.Count -eq 0) { return }
    Em-Segundo-Plano {
        param($docs)
        foreach ($d in $docs) { Remove-PrintJob -InputObject $d -ErrorAction SilentlyContinue }
    } @(, $docs) -Limite 30 | Out-Null
}

# Executa um trabalho pesado sem congelar a janela
# -Limite: segundos até desistir (0 = espera o quanto for preciso). Se desistir, devolve nada
# e marca $script:WindowsDemorou, para o conserto reiniciar o serviço de impressão.
function Em-Segundo-Plano([scriptblock]$bloco, $argumentos = @(), [int]$Limite = 0) {
    if (-not $script:Form) { return (& $bloco @argumentos) }
    # Um espaço por vez; se o atual ainda estiver ocupado (ou preso), usa outro
    if (-not $script:EspacoTrabalho -or $script:EspacoTrabalho.RunspaceStateInfo.State -ne 'Opened' -or
            $script:EspacoTrabalho.RunspaceAvailability -ne 'Available') {
        $script:EspacoTrabalho = [runspacefactory]::CreateRunspace()
        $script:EspacoTrabalho.Open()
    }
    $ps = [powershell]::Create()
    $ps.Runspace = $script:EspacoTrabalho
    [void]$ps.AddScript($bloco.ToString())
    foreach ($a in $argumentos) { [void]$ps.AddArgument($a) }
    $h = $ps.BeginInvoke()
    $fim = $null; if ($Limite -gt 0) { $fim = (Get-Date).AddSeconds($Limite) }
    while (-not $h.IsCompleted) {
        if ($fim -and (Get-Date) -gt $fim) {
            # O Windows não respondeu a tempo: deixa a consulta para trás e segue
            try { [void]$ps.BeginStop($null, $null) } catch { }
            $script:EspacoTrabalho = $null
            $script:WindowsDemorou = $true
            Registrar "O serviço de impressão do Windows não respondeu em $Limite segundos."
            return $null
        }
        [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 40
    }
    $r = $null
    try { $r = $ps.EndInvoke($h) } catch { }
    $ps.Dispose()
    return $r
}

function Responde($ip) {
    $ping = New-Object System.Net.NetworkInformation.Ping
    try { if ($ping.Send($ip, 800).Status -eq 'Success') { return $true } } catch { }
    # Algumas impressoras e redes bloqueiam o "ping": testa as portas de impressão
    $clientes = @()
    foreach ($porta in 9100, 631, 80) {
        $c = New-Object System.Net.Sockets.TcpClient
        $clientes += [pscustomobject]@{ C = $c; T = $c.ConnectAsync($ip, $porta) }
    }
    $limite = (Get-Date).AddMilliseconds(1500)
    $ok = $false
    while ((Get-Date) -lt $limite -and -not $ok) {
        foreach ($x in $clientes) { if ($x.T.IsCompleted -and -not $x.T.IsFaulted -and $x.C.Connected) { $ok = $true } }
        if (-not $ok) { Start-Sleep -Milliseconds 100; Respirar }
    }
    foreach ($x in $clientes) { $x.C.Close() }
    if ($ok) { return $true }
    try { if ($ping.Send($ip, 1200).Status -eq 'Success') { return $true } } catch { }
    return $false
}

function IP-Da-Impressora($p) {
    $porta = Get-PrinterPort -Name $p.PortName
    if ($porta.PrinterHostAddress) { return $porta.PrinterHostAddress }
    if ($p.PortName -match '(\d{1,3}\.){3}\d{1,3}') { return $Matches[0] }
    return $null
}

function Tipo-Conexao($p) {
    if ($p.PortName -like 'USB*') { return 'Cabo USB' }
    if ($p.PortName -like 'WSD*') { return 'Wi-Fi (modo WSD, instável)' }
    $ip = IP-Da-Impressora $p
    if ($ip) { return "Wi-Fi · IP $ip" }
    if ($p.Type -eq 'Connection' -or $p.Name -like '\\*') { return 'Compartilhada por outro PC' }
    return "Porta $($p.PortName)"
}

function Esta-Desconectada($p) {
    $cim = Get-Cim $p.Name
    return ($cim.WorkOffline -eq $true -or "$($p.PrinterStatus)" -match 'Offline|Error|Erro')
}

function Desligar-SNMP($nomePorta) {
    $chave = "HKLM:\SYSTEM\CurrentControlSet\Control\Print\Monitors\Standard TCP/IP Port\Ports\$nomePorta"
    if (Test-Path $chave) {
        Set-ItemProperty -Path $chave -Name 'SNMP Enabled' -Value 0 -Type DWord
        return $true
    }
    return $false
}

function Escolher-Impressora($pergunta) {
    $lista = Get-Impressoras
    if ($lista.Count -eq 0) { Erro 'Nenhuma impressora instalada foi encontrada.'; Avisar 'Não encontrei nenhuma impressora instalada. Clique em "Instalar impressora".'; return $null }
    if ($lista.Count -eq 1) { return $lista[0] }   # só uma: nem pergunta
    $i = Escolher $pergunta ($lista | ForEach-Object { $_.Name })
    if ($i -ge 0) { return $lista[$i] }
    return $null
}

function Definir-Padrao($nome) {
    $cim = Get-Cim $nome
    if ($cim) { Invoke-CimMethod -InputObject $cim -MethodName SetDefaultPrinter | Out-Null; return $true }
    return $false
}

function Esperar-Job($job) {
    while ($job.State -eq 'Running' -or $job.State -eq 'NotStarted') { Respirar; Start-Sleep -Milliseconds 200 }
    $r = Receive-Job $job
    Remove-Job $job -Force
    return $r
}

# --- Reencontrar a impressora quando o roteador troca o IP ---
function Get-MAC($ip) {
    Responde $ip | Out-Null
    $viz = Get-NetNeighbor -IPAddress $ip -AddressFamily IPv4 | Select-Object -First 1
    if ($viz -and $viz.LinkLayerAddress -and $viz.LinkLayerAddress -notmatch '^(00-){5}00$|^(FF-){5}FF$') {
        return $viz.LinkLayerAddress.ToUpper()
    }
    return $null
}

function MAC-Salvo($nome) {
    if (Test-Path $ArqEnderecos) {
        foreach ($l in Get-Content $ArqEnderecos -Encoding UTF8) {
            $x = $l -split "`t"
            if ($x[0] -eq $nome) { return $x[1] }
        }
    }
    return $null
}

function Lembrar-MAC($nome, $ip) {
    $mac = Get-MAC $ip
    if (-not $mac) { return }
    if ((MAC-Salvo $nome) -eq $mac) { return }
    $linhas = @()
    if (Test-Path $ArqEnderecos) { $linhas = @(Get-Content $ArqEnderecos -Encoding UTF8 | Where-Object { $_ -and ($_ -split "`t")[0] -ne $nome }) }
    $linhas += "$nome`t$mac"
    Set-Content -Path $ArqEnderecos -Value $linhas -Encoding UTF8
}

function Modelo-Cache($ip) {
    if (-not $script:Modelos.ContainsKey($ip)) { $script:Modelos[$ip] = Modelo-Impressora $ip }
    return $script:Modelos[$ip]
}

function Reencontrar($p) {
    if ($null -eq $script:RedeCache) { $script:RedeCache = @(Procurar-Rede) }
    $ipAntigo = IP-Da-Impressora $p
    $usados = @(Get-Printer | Where-Object { $_.Name -ne $p.Name } | ForEach-Object { IP-Da-Impressora $_ })

    # 1º pelo endereço físico guardado (certeiro, mesmo com 2 Epson iguais)
    $mac = MAC-Salvo $p.Name
    if ($mac) {
        foreach ($r in $script:RedeCache) {
            if ($r.Ip -ne $ipAntigo -and (Get-MAC $r.Ip) -eq $mac) { return $r.Ip }
        }
    }
    # 2º pelo modelo (só se houver uma única impressora daquele modelo)
    $candidatas = @()
    foreach ($r in $script:RedeCache) {
        if ($usados -contains $r.Ip) { continue }
        $m = Modelo-Cache $r.Ip
        if (-not $m) { continue }
        $m = ($m -replace '(?i)\bseries\b', '').Trim()
        if ($m -and ($p.DriverName -like "*$m*" -or $p.Name -like "*$m*")) { $candidatas += $r.Ip }
    }
    if ($candidatas.Count -eq 1) { return $candidatas[0] }
    return $null
}

# Driver universal do Windows (IPP ou Mopria): ele só imprime pela conexão IPP.
# Pela conexão direta (porta 9100), a folha sai quase em branco, com símbolos estranhos.
function Driver-Pede-IPP($p) { return ("$($p.DriverName)" -match '(?i)\bIPP\b|Mopria') }

function Porta-Aberta($ip, $porta, $ms = 2000) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $t = $c.ConnectAsync($ip, $porta)
        $limite = (Get-Date).AddMilliseconds($ms)
        while (-not $t.IsCompleted -and (Get-Date) -lt $limite) { Start-Sleep -Milliseconds 100; Respirar }
        return ($t.IsCompleted -and -not $t.IsFaulted -and $c.Connected)
    } catch { return $false } finally { $c.Close() }
}

function Trocar-IP($p, $ip) {
    if ((Driver-Pede-IPP $p) -or $p.PortName -match '^https?://') {
        # Só apaga e recria a impressora se a conexão IPP responder; senão, ela poderia sumir
        if (-not (Porta-Aberta $ip 631)) { Registrar """$($p.Name)"": a conexão IPP não respondeu no IP $ip; nada foi trocado."; return $false }
        $nome = $p.Name
        $eraPadrao = [bool](Get-Cim $nome).Default
        $driverAntes = $p.DriverName
        $portaAntes = $p.PortName
        Remove-Printer -Name $nome
        $errosIpp = @()
        Add-Printer -Name $nome -IppURL "http://$($ip):631/ipp/print" -ErrorVariable +errosIpp
        if (-not (Esperar-Impressora $nome 25)) {
            Anotar-Falha "troca para a conexão IPP de ""$nome""" $errosIpp
            # Tenta a conexão direta com o driver do fabricante, se ele já estiver instalado
            $drvFab = Driver-Do-Fabricante $nome $ip
            if ($drvFab -and (Porta-Aberta $ip 9100)) {
                Info "Tentando a conexão direta com o driver ""$drvFab""..."
                $nomePorta = "IP_$ip"
                if (-not (Get-PrinterPort -Name $nomePorta -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $nomePorta -PrinterHostAddress $ip }
                Desligar-SNMP $nomePorta | Out-Null
                Add-Printer -Name $nome -DriverName $drvFab -PortName $nomePorta
                if (Esperar-Impressora $nome 15) {
                    if ($eraPadrao) { Definir-Padrao $nome | Out-Null }
                    Registrar """$nome"" passou para o driver do fabricante ($drvFab) no IP $ip."
                    Lembrar-MAC $nome $ip
                    return $true
                }
                Anotar-Falha "conexão direta de ""$nome"" com o driver do fabricante"
            }
            # Nada funcionou: devolve a impressora como estava, para ela não sumir
            Add-Printer -Name $nome -DriverName $driverAntes -PortName $portaAntes
            Esperar-Impressora $nome 10 | Out-Null
            if ($eraPadrao) { Definir-Padrao $nome | Out-Null }
            Registrar """$nome"" foi recolocada como estava (driver $driverAntes, porta $portaAntes)."
            return $false
        }
        if ($eraPadrao) { Definir-Padrao $nome | Out-Null }
    } else {
        $nomePorta = "IP_$ip"
        if (-not (Get-PrinterPort -Name $nomePorta)) { Add-PrinterPort -Name $nomePorta -PrinterHostAddress $ip }
        Desligar-SNMP $nomePorta | Out-Null
        Set-Printer -Name $p.Name -PortName $nomePorta
    }
    $agora = Get-Printer -Name $p.Name
    if ($agora -and (IP-Da-Impressora $agora) -eq $ip) {
        Lembrar-MAC $p.Name $ip
        Registrar """$($p.Name)"" mudou para o IP $ip"
        return $true
    }
    return $false
}

# Driver do fabricante já instalado no Windows para o modelo desta impressora (nunca o genérico IPP/Mopria)
function Driver-Do-Fabricante($nome, $ip) {
    $codigo = $null
    $texto = "$nome"
    if ($ip -and $texto -notmatch '\d{3,5}') {
        if ($null -eq $script:Modelos) { $script:Modelos = @{} }
        $texto += " $(Modelo-Cache $ip)"
    }
    if ($texto -match '\b([A-Za-z]{1,4}-?\d{3,5}[A-Za-z]?)\b') { $codigo = $Matches[1] }
    if (-not $codigo) { return $null }
    return (Get-PrinterDriver -ErrorAction Ignore | ForEach-Object { $_.Name } |
        Where-Object { $_ -match "(?i)\b$([regex]::Escape($codigo))\b" -and $_ -notmatch '(?i)\bIPP\b|Mopria|Class Driver' } | Select-Object -First 1)
}

# Corrige a impressora que ficou com o driver universal na conexão direta (porta 9100).
# Devolve $true se corrigiu, $false se tentou e não conseguiu, $null se não havia nada a corrigir.
function Corrigir-Driver-Universal($p) {
    if (-not (Driver-Pede-IPP $p)) { return $null }
    if ($p.PortName -match '^https?://' -or $p.PortName -like 'WSD*' -or $p.PortName -like 'USB*') { return $null }
    $ip = IP-Da-Impressora $p
    if (-not $ip) { return $null }
    if (Trocar-IP $p $ip) {
        Registrar """$($p.Name)"": o driver universal estava na conexão direta; passou para a conexão IPP."
        return $true
    }
    return $false
}

# --- Busca na rede ------------------------------------------
function Pedido-SNMP([byte[]]$oid) {
    $vb   = @(0x06, $oid.Length) + $oid + @(0x05, 0x00)
    $vbs  = @(0x30, $vb.Count) + $vb
    $vbl  = @(0x30, $vbs.Count) + $vbs
    $pdu  = @(0x02, 0x01, 0x01, 0x02, 0x01, 0x00, 0x02, 0x01, 0x00) + $vbl
    $pduT = @(0xA0, $pdu.Count) + $pdu
    $msg  = @(0x02, 0x01, 0x00, 0x04, 0x06) + [byte[]][Text.Encoding]::ASCII.GetBytes('public') + $pduT
    return , ([byte[]](@(0x30, $msg.Count) + $msg))
}

function Ler-SNMP($ip, [byte[]]$oid) {
    $udp = New-Object System.Net.Sockets.UdpClient
    $udp.Client.ReceiveTimeout = 1500
    try {
        $pkt = Pedido-SNMP $oid
        $udp.Connect($ip, 161)
        [void]$udp.Send($pkt, $pkt.Length)
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        $r = $udp.Receive([ref]$ep)
        for ($i = 0; $i -le $r.Length - $oid.Length; $i++) {
            $igual = $true
            for ($j = 0; $j -lt $oid.Length; $j++) { if ($r[$i + $j] -ne $oid[$j]) { $igual = $false; break } }
            if (-not $igual) { continue }
            $k = $i + $oid.Length
            if ($r[$k] -ne 0x04) { return $null }
            $tam = [int]$r[$k + 1]; $k += 2
            if ($tam -band 0x80) {
                $nb = $tam -band 0x7F; $tam = 0
                for ($m = 0; $m -lt $nb; $m++) { $tam = ($tam * 256) + $r[$k + $m] }
                $k += $nb
            }
            $txt = [Text.Encoding]::ASCII.GetString($r, $k, $tam).Trim([char]0).Trim()
            if ($txt) { return $txt }
            return $null
        }
    } catch { } finally { $udp.Close() }
    return $null
}

function Modelo-Impressora($ip) {
    $m = Ler-SNMP $ip ([byte[]](0x2B, 0x06, 0x01, 0x02, 0x01, 0x19, 0x03, 0x02, 0x01, 0x03, 0x01))
    if (-not $m) {
        $m = Ler-SNMP $ip ([byte[]](0x2B, 0x06, 0x01, 0x02, 0x01, 0x01, 0x01, 0x00))
        if ($m) { $m = ($m -split '[;,\r\n]')[0].Trim() }
    }
    if ($m -and $m.Length -gt 60) { $m = $m.Substring(0, 60).Trim() }
    Respirar
    return $m
}

function Procurar-Rede {
    $achados = @{}
    $meusIPs = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object {
        $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.PrefixLength -ge 16 })
    $bases = @{}
    foreach ($meu in $meusIPs) { $bases[((($meu.IPAddress -split '\.')[0..2]) -join '.')] = $meu.IPAddress }
    foreach ($base in $bases.Keys) {
        $tentativas = New-Object System.Collections.ArrayList
        foreach ($i in 1..254) {
            $ip = "$base.$i"
            if ($ip -eq $bases[$base]) { continue }
            foreach ($porta in 9100, 631) {
                $cli = New-Object System.Net.Sockets.TcpClient
                [void]$tentativas.Add([pscustomobject]@{ Ip = $ip; Porta = $porta; Cliente = $cli; Tarefa = $cli.ConnectAsync($ip, $porta) })
            }
        }
        foreach ($x in 1..12) { Start-Sleep -Milliseconds 200; Respirar }
        foreach ($t in $tentativas) {
            if ($t.Tarefa.IsCompleted -and -not $t.Tarefa.IsFaulted -and $t.Cliente.Connected) {
                if (-not $achados.ContainsKey($t.Ip)) { $achados[$t.Ip] = New-Object System.Collections.ArrayList }
                [void]$achados[$t.Ip].Add($t.Porta)
            }
            $t.Cliente.Close()
        }
    }
    foreach ($ip in ($achados.Keys | Sort-Object { [version]$_ })) {
        [pscustomobject]@{ Ip = $ip; Portas = @($achados[$ip]) }
    }
}

# ============================================================
#   WI-FI DO COMPUTADOR
#   O programa só confere e informa o Wi-Fi; quem conecta é a pessoa.
# ============================================================
$ArqRede = Join-Path $PastaConfig 'rede-wifi.txt'

function Placas-WiFi {
    @(Get-NetAdapter -Physical -ErrorAction Ignore | Where-Object {
        "$($_.PhysicalMediaType) $($_.MediaType) $($_.InterfaceDescription) $($_.Name)" -match '(?i)802\.11|wi-?fi|wireless|sem fio|wlan' })
}

function Nome-WiFi-Atual {
    foreach ($l in @(netsh.exe wlan show interfaces)) { if ($l -match '^\s*SSID\s*:\s*(.+?)\s*$') { return $Matches[1] } }
    # Windows 11 com a Localização desligada esconde o nome: usa o nome da conexão de rede
    foreach ($pl in @(Placas-WiFi | Where-Object { "$($_.Status)" -eq 'Up' })) {
        $perfil = Get-NetConnectionProfile -InterfaceIndex $pl.ifIndex -ErrorAction Ignore | Select-Object -First 1
        if ($perfil -and $perfil.Name) { return $perfil.Name }
    }
    return $null
}

# Redes que o computador já conhece (com a senha salva no Windows)
function Redes-Salvas {
    $secao = $false; $redes = @()
    foreach ($l in @(netsh.exe wlan show profiles)) {
        if ($l -match '(?i)^\s*(perfis de usu|user profiles)') { $secao = $true; continue }
        if ($secao -and $l -match '\s:\s(.+?)\s*$') { $redes += $Matches[1] }
    }
    return $redes
}

function Redes-Visiveis {
    $saida = @(netsh.exe wlan show networks mode=bssid)
    $script:WiFiSemLocalizacao = [bool](($saida -join ' ') -match '(?i)location|localiza')
    $redes = @(foreach ($l in $saida) { if ($l -match '^SSID \d+\s*:\s*(.+?)\s*$') { $Matches[1] } })
    return @($redes | Select-Object -Unique)
}

# Guarda a rede em que a impressora está funcionando
function Lembrar-Rede {
    $nome = Nome-WiFi-Atual
    if (-not $nome) { return }
    $antes = $null
    if (Test-Path $ArqRede) { $antes = (Get-Content $ArqRede -Raw -Encoding UTF8).Trim() }
    if ($antes -ne $nome) { Set-Content -Path $ArqRede -Value $nome -Encoding UTF8; Registrar "Rede Wi-Fi da impressora: $nome" }
}



function Alguma-Responde($ips) {
    foreach ($ip in $ips) { if (Responde $ip) { return $true } }
    return $false
}

# O Wi-Fi do computador está na mesma rede (faixa de endereços) da impressora?
# Vale mesmo com cabo de rede ligado: confere só a placa de Wi-Fi.
function Mesma-Sub-Rede($a, $b, $prefixo) {
    try {
        $ba = ([System.Net.IPAddress]::Parse($a)).GetAddressBytes(); $bb = ([System.Net.IPAddress]::Parse($b)).GetAddressBytes()
        for ($n = 0; $n -lt 4; $n++) {
            $bits = [Math]::Max(0, [Math]::Min(8, $prefixo - 8 * $n))
            $m = (0xFF -shl (8 - $bits)) -band 0xFF
            if (($ba[$n] -band $m) -ne ($bb[$n] -band $m)) { return $false }
        }
        return $true
    } catch { return $false }
}
function WiFi-Na-Rede-Da-Impressora($ips) {
    if (@($ips).Count -eq 0) { return $true }
    foreach ($pl in @(Placas-WiFi | Where-Object { "$($_.Status)" -eq 'Up' })) {
        foreach ($end in @(Get-NetIPAddress -InterfaceIndex $pl.ifIndex -AddressFamily IPv4 -ErrorAction Ignore)) {
            if ($end.IPAddress -like '169.254.*') { continue }
            foreach ($ip in $ips) { if (Mesma-Sub-Rede $end.IPAddress $ip $end.PrefixLength) { return $true } }
        }
    }
    return $false
}




# ============================================================
#   CONSERTO INTELIGENTE
#   Primeiro descobre o problema, depois faz só o necessário,
#   e no fim explica em palavras simples o que achou.
# ============================================================
$script:FiltroVirtual = 'PDF|XPS|OneNote|Fax|Send To|Enviar para'

function Erro-Fisico($cim) {
    switch ([int]$cim.DetectedErrorState) {
        4  { return 'está sem papel. Coloque papel na bandeja.' }
        5  { return 'está com pouca tinta.' }
        6  { return 'está sem tinta. Troque ou reabasteça.' }
        7  { return 'está com uma tampa aberta. Feche todas as tampas.' }
        8  { return 'está com papel enroscado. Abra com cuidado e tire o papel.' }
        10 { return 'está pedindo manutenção. Veja a luz piscando ou a tela dela.' }
        11 { return 'está com a bandeja de saída cheia. Retire as folhas.' }
    }
    return $null
}

function Esta-Pausada($p, $cim) {
    return ("$($p.PrinterStatus)" -match 'Paused|Pausad' -or [int]$cim.ExtendedPrinterStatus -eq 8)
}

# Como este computador está ligado à rede: cabo, Wi-Fi, qual Wi-Fi
function Situacao-Rede {
    $placas = @(Get-NetAdapter -Physical)
    $wifi = @($placas | Where-Object { "$($_.PhysicalMediaType) $($_.MediaType) $($_.InterfaceDescription) $($_.Name)" -match '(?i)802\.11|wi-?fi|wireless|sem fio|wlan' })
    $cabo = @($placas | Where-Object { $_.Status -eq 'Up' -and $wifi -notcontains $_ })
    $wifiLigado = [bool]($wifi | Where-Object { $_.Status -eq 'Up' })
    $nomeWifi = $null
    if ($wifiLigado) {
        foreach ($l in (netsh.exe wlan show interfaces)) { if ($l -match '^\s*SSID\s*:\s*(.+?)\s*$') { $nomeWifi = $Matches[1]; break } }
    }
    [pscustomobject]@{ Cabo = ($cabo.Count -gt 0); TemWifi = ($wifi.Count -gt 0); WifiLigado = $wifiLigado; NomeWifi = $nomeWifi }
}

# Dica de rede em palavras simples, para quando a impressora não aparece ou o erro não some
function Dica-Rede {
    if ($script:DicaRede) { return $script:DicaRede }
    $r = Situacao-Rede
    $dica = 'O computador precisa estar conectado à mesma rede Wi-Fi da impressora. '
    if ($r.Cabo -and $r.TemWifi -and -not $r.WifiLigado) {
        $dica += 'Este computador está usando cabo de rede, mas não está conectado ao Wi-Fi. Mesmo com o cabo, conecte-o também ao Wi-Fi da impressora.'
    } elseif ($r.Cabo -and -not $r.TemWifi) {
        $dica += 'Este computador usa somente cabo de rede. Verifique se o cabo está ligado ao mesmo roteador do Wi-Fi da impressora; se estiver ligado a outro aparelho, como o modem da operadora, o computador ficará em uma rede diferente.'
    } elseif ($r.Cabo -and $r.WifiLigado) {
        $dica += "Mesmo usando cabo de rede, mantenha o computador conectado ao Wi-Fi da impressora. No momento, ele está no Wi-Fi ""$($r.NomeWifi)""; verifique se a impressora está nessa mesma rede."
    } elseif ($r.WifiLigado -and $r.NomeWifi) {
        $dica += "No momento, ele está no Wi-Fi ""$($r.NomeWifi)"". Se o local tiver mais de uma rede Wi-Fi (por exemplo, uma ""5G"" ou uma de ""visitantes""), conecte o computador à mesma rede da impressora."
    } elseif ($r.TemWifi -and -not $r.WifiLigado) {
        $dica += 'O Wi-Fi deste computador está desligado. Ligue-o e conecte-se à mesma rede Wi-Fi da impressora, mesmo que o computador esteja usando cabo de rede.'
    } else {
        $dica += 'Mesmo que ele use cabo de rede, conecte-o também ao Wi-Fi da impressora.'
    }
    $script:DicaRede = $dica
    return $dica
}

function Meus-IPs {
    @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
        ForEach-Object { $_.IPAddress })
}

function Mesma-Rede($ip) {
    $base = (($ip -split '\.')[0..2]) -join '.'
    foreach ($meu in Meus-IPs) { if ($meu.StartsWith("$base.")) { return $true } }
    return $false
}

# Documentos travados: com erro, ou parados há muito tempo
function Documentos-Travados($nome) {
    @(Fila-De $nome | Where-Object {
        "$($_.JobStatus)" -match 'Error|Erro|Blocked|Deleting|Offline' -or
        ($_.SubmittedTime -and ((Get-Date) - $_.SubmittedTime).TotalMinutes -gt 15 -and "$($_.JobStatus)" -notmatch 'Printing|Imprimindo')
    })
}

function Reiniciar-Spooler([switch]$LimparFila) {
    Info 'Reiniciando o serviço de impressão do Windows...'
    $limpar = [bool]$LimparFila
    Em-Segundo-Plano {
        param($limpar)
        Stop-Service -Name Spooler -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        # Se o serviço travou e não parou, encerra o processo dele
        if ((Get-Service Spooler).Status -ne 'Stopped') { Stop-Process -Name spoolsv -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }
        if ($limpar) { Remove-Item "$env:SystemRoot\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue }
        Set-Service -Name Spooler -StartupType Automatic
        Start-Service -Name Spooler -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    } @($limpar) -Limite 90 | Out-Null
    return ((Get-Service Spooler).Status -eq 'Running')
}

function Consertar-Inteligente([switch]$Completo) {
    $script:DicaRede = $null
    $achados = New-Object System.Collections.ArrayList     # o que estava errado e foi consertado
    $pendencias = New-Object System.Collections.ArrayList  # o que a pessoa precisa fazer
    Titulo 'Procurando o problema...'
    Registrar '--- Conserto iniciado ---'
    $script:WindowsDemorou = $false

    $script:DicaRede = $null
    $temRede = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
    if (-not $temRede) {
        Aviso 'Este computador está sem rede.'
        [void]$pendencias.Add('Este computador está sem conexão com o Wi-Fi ou com a internet. Conecte-o ao Wi-Fi e tente novamente.')
    }

    # 2) O serviço de impressão do Windows está funcionando?
    if ((Get-Service Spooler).Status -ne 'Running') {
        Info 'O serviço de impressão estava parado.'
        if (Reiniciar-Spooler) { Ok 'O serviço de impressão foi reativado.'; [void]$achados.Add('O serviço de impressão do Windows estava parado e foi reativado.') }
        else { Erro 'O serviço de impressão não iniciou.'; [void]$pendencias.Add('O serviço de impressão do Windows não iniciou. Reinicie o computador.'); return [pscustomobject]@{ Achados = $achados; Pendencias = $pendencias } }
    }

    $lista = Get-Impressoras
    if ($lista.Count -eq 0 -and $script:WindowsDemorou) {
        # O Windows travou ao listar as impressoras: reinicia o serviço e tenta de novo
        Aviso 'O serviço de impressão do Windows não respondeu. Reiniciando...'
        if (Reiniciar-Spooler) { [void]$achados.Add('O serviço de impressão do Windows estava travado e foi reiniciado.') }
        $script:WindowsDemorou = $false
        $lista = Get-Impressoras
    }
    if ($lista.Count -eq 0) {
        [void]$pendencias.Add('Não há nenhuma impressora instalada. Clique em "Instalar impressora".')
        return [pscustomobject]@{ Achados = $achados; Pendencias = $pendencias }
    }
    $script:RedeCache = $null
    $script:Modelos = @{}
    $precisaReiniciar = [bool]$Completo
    $temUSBDesligada = $false

    foreach ($p in $lista) {
        Info ''
        Escrever $p.Name $script:Cor.Texto -Negrito
        $cim = Get-Cim $p.Name

        # Modo "usar offline"
        if ($cim.WorkOffline) {
            $cim | Set-CimInstance -Property @{ WorkOffline = $false }
            Ok 'Estava marcada como "offline" e foi reativada.'
            [void]$achados.Add("$($p.Name) estava marcada como ""offline"" no Windows e foi reativada.")
        }
        # Pausada
        if (Esta-Pausada $p $cim) {
            Invoke-CimMethod -InputObject $cim -MethodName Resume | Out-Null
            Ok 'Estava pausada, e a impressão foi retomada.'
            [void]$achados.Add("$($p.Name) estava pausada, e a impressão foi retomada.")
        }
        # Problema na própria impressora (papel, tinta, tampa...)
        $fisico = Erro-Fisico $cim
        if ($fisico) { Aviso "A impressora $fisico"; [void]$pendencias.Add("$($p.Name) $fisico") }

        # Driver universal na conexão direta: a folha sai quase em branco, com símbolos estranhos
        if ($temRede) {
            $corrigiu = Corrigir-Driver-Universal $p
            if ($corrigiu -eq $true) {
                Ok 'A conexão estava errada para o driver desta impressora e foi corrigida.'
                [void]$achados.Add("$($p.Name) estava com uma conexão que fazia a impressão sair com símbolos estranhos. A conexão foi corrigida.")
                $precisaReiniciar = $true
                $p = Get-Printer -Name $p.Name
            } elseif ($corrigiu -eq $false) {
                Aviso 'A conexão desta impressora pode fazer a impressão sair com símbolos estranhos.'
                [void]$pendencias.Add("Se a impressão da $($p.Name) sair com símbolos estranhos, instale o driver do fabricante (para Epson, no site epson.com.br). Depois, remova a impressora em ""Mais opções"" e instale de novo em ""Instalar impressora"".")
            }
        }

        # Conexão
        $ip = IP-Da-Impressora $p
        if ($ip -and $temRede) {
            Info "Testando a conexão com $ip..."
            if (Responde $ip) {
                Ok 'Respondeu na rede.'
                Lembrar-Rede
                Lembrar-MAC $p.Name $ip
            } else {
                Aviso "Não respondeu no endereço $ip. Procurando na rede..."
                $novo = Reencontrar $p
                if ($novo -and (Trocar-IP $p $novo)) {
                    Ok "Encontrada! Ela mudou para o endereço $novo e foi reconectada."
                    [void]$achados.Add("$($p.Name) mudou de endereço na rede ($ip → $novo) e foi reconectada.")
                    $precisaReiniciar = $true
                } elseif (-not (Mesma-Rede $ip)) {
                    Erro 'O computador parece estar em outra rede Wi-Fi.'
                    [void]$pendencias.Add("$($p.Name) está em outra rede. $(Dica-Rede)")
                } else {
                    Erro 'Não encontrei a impressora na rede.'
                    [void]$pendencias.Add("$($p.Name) não respondeu. Verifique se ela está ligada e com a luz do Wi-Fi acesa.")
                    [void]$pendencias.Add((Dica-Rede))
                    [void]$pendencias.Add('Se estiver tudo certo, desligue e ligue a impressora, aguarde um minuto e tente novamente.')
                }
            }
        } elseif ($p.PortName -like 'WSD*') {
            Aviso 'Está conectada pelo modo WSD, que costuma cair com frequência.'
            $novo = $null
            if (-not $Auto -and $temRede) { Info 'Procurando a impressora na rede...'; $novo = Reencontrar $p }
            if ($novo) {
                if (Perguntar "Encontrei ""$($p.Name)"" no endereço $novo.`n`nDeseja trocar para a conexão direta pelo endereço, que é mais estável?") {
                    if (Trocar-IP $p $novo) {
                        Ok "Agora ela está ligada pelo endereço $novo."
                        [void]$achados.Add("$($p.Name) estava em um modo de conexão instável (WSD) e passou para a conexão direta.")
                        $precisaReiniciar = $true
                        $p = Get-Printer -Name $p.Name
                    } else {
                        Aviso 'O Windows não aceitou a conexão direta com o driver atual.'
                        $site = 'no site do fabricante'
                        if ("$($p.Name) $($p.DriverName)" -match '(?i)epson') { $site = 'no site epson.com.br (procure o modelo e baixe o "Pacote de Drivers e Utilitários")' }
                        [void]$pendencias.Add("$($p.Name) está com o driver genérico do Windows, que costuma travar. Instale o driver do fabricante $site, escolha a conexão Wi-Fi e depois clique novamente em ""Não está imprimindo"".")
                    }
                }
            } elseif (-not $Auto -and (Esta-Desconectada $p)) {
                Erro 'Não encontrei a impressora na rede.'
                [void]$pendencias.Add("$($p.Name) não foi encontrada na rede. Verifique se ela está ligada e com a luz do Wi-Fi acesa.")
                [void]$pendencias.Add((Dica-Rede))
            }
        } elseif ($p.PortName -like 'USB*' -and (Esta-Desconectada $p)) {
            $temUSBDesligada = $true
        }

        # Fila de impressão
        $travados = Documentos-Travados $p.Name
        if ($travados.Count -gt 0) {
            Info "$($travados.Count) documento(s) travado(s) na fila. Removendo..."
            Apagar-Documentos $travados
            Start-Sleep -Seconds 1
            if ((Documentos-Travados $p.Name).Count -gt 0) { $precisaReiniciar = $true }
            Ok 'Fila destravada.'
            [void]$achados.Add("$($p.Name) tinha $($travados.Count) documento(s) travado(s) na fila, que foram removidos. Envie a impressão novamente.")
            if ($p.PortName -like 'WSD*' -and (Driver-Pede-IPP $p)) {
                [void]$pendencias.Add("Se a $($p.Name) continuar sem imprimir, instale o driver do fabricante (para Epson, no site epson.com.br) e escolha a conexão Wi-Fi. O driver genérico do Windows que ela usa agora costuma travar.")
            }
        }
    }

    if ($script:WindowsDemorou) {
        Aviso 'O serviço de impressão do Windows estava demorando para responder.'
        [void]$achados.Add('O serviço de impressão do Windows estava travado e foi reiniciado.')
        $precisaReiniciar = $true
    }
    # 3) Só reinicia o serviço quando é preciso (fila que não saiu, troca de endereço ou conserto completo)
    if ($precisaReiniciar) {
        if (Reiniciar-Spooler -LimparFila) {
            Ok 'Serviço de impressão reiniciado e fila limpa.'
            if ($Completo -and $achados.Count -eq 0) { [void]$achados.Add('O serviço de impressão foi reiniciado e a fila foi limpa.') }
        }
    }

    # 4) Cabo USB: procura de novo, como tirar e pôr o cabo
    if ($temUSBDesligada) {
        Info 'Procurando a impressora no cabo USB...'
        pnputil.exe /scan-devices | Out-Null
        Start-Sleep -Seconds 3; Respirar
        $ainda = @(Get-Impressoras | Where-Object { $_.PortName -like 'USB*' -and (Esta-Desconectada $_) })
        if ($ainda.Count -gt 0) { [void]$pendencias.Add('A impressora conectada pelo cabo USB não foi encontrada. Retire o cabo, aguarde cinco segundos e conecte-o novamente (de preferência, em outra entrada USB).') }
        else { Ok 'Impressora USB encontrada.'; [void]$achados.Add('A impressora conectada pelo cabo USB não estava aparecendo e foi encontrada novamente.') }
    }

    # 5) A impressora padrão certa? (muita gente "imprime" no PDF sem saber)
    $padrao = Padrao-Qualquer-Cim
    $principal = $null
    if (Test-Path $ArqPrincipal) { $principal = (Get-Content $ArqPrincipal -Raw).Trim() }
    if ($principal -and (Get-Printer -Name $principal) -and $padrao.Name -ne $principal) {
        Definir-Padrao $principal | Out-Null
        Ok """$principal"" voltou a ser a impressora padrão."
        [void]$achados.Add("A impressora padrão era ""$($padrao.Name)"" e foi trocada para ""$principal"".")
    } elseif (-not $principal -and $padrao -and $padrao.Name -match $script:FiltroVirtual) {
        $reais = Get-Impressoras
        if ($reais.Count -eq 1) {
            Definir-Padrao $reais[0].Name | Out-Null
            Ok """$($reais[0].Name)"" agora é a impressora padrão."
            [void]$achados.Add("O Windows estava enviando as impressões para ""$($padrao.Name)"", que não é uma impressora física. A impressora padrão foi trocada para ""$($reais[0].Name)"".")
        }
    }

    # 6) Impressoras repetidas ("Cópia 1"), que confundem na hora de imprimir
    if (-not $Auto) {
        foreach ($copia in @(Get-Impressoras | Where-Object { $_.Name -match '\((Cópia|Copia|Copy) \d+\)\s*$' })) {
            $original = ($copia.Name -replace '\s*\((Cópia|Copia|Copy) \d+\)\s*$', '').Trim()
            if (-not (Get-Printer -Name $original)) { continue }
            if (Perguntar ("A mesma impressora aparece duas vezes:`n`n• $original`n• $($copia.Name)`n`n" +
                    "Isso pode causar confusão na hora de imprimir. Deseja remover a cópia ""$($copia.Name)""?")) {
                Remove-Printer -Name $copia.Name
                if (-not (Get-Printer -Name $copia.Name)) {
                    Ok "Cópia repetida removida: $($copia.Name)."
                    [void]$achados.Add("A impressora estava duplicada (""$($copia.Name)""), e a cópia foi removida.")
                }
            }
        }
    }

    Registrar '--- Conserto terminado ---'
    return [pscustomobject]@{ Achados = $achados; Pendencias = $pendencias }
}

# Usado pelo modo automático e pelo "Conserto completo" do ícone
function Consertar { Consertar-Inteligente -Completo | Out-Null }

# Envia a página de teste e confere se a folha realmente saiu do computador.
# "Enviada" só quer dizer que o Windows aceitou; se ela fica parada na fila, a impressora não está recebendo.
function Enviar-Teste($nome) {
    $antes = @(Fila-De $nome | ForEach-Object { $_.Id })
    $cim = Get-Cim $nome
    $r = $null
    if ($cim) {
        $r = @(Em-Segundo-Plano {
            param($cim)
            Invoke-CimMethod -InputObject $cim -MethodName PrintTestPage
        } @($cim) -Limite 60 | Where-Object { $_ }) | Select-Object -First 1
    }
    if (-not $r -or $r.ReturnValue -ne 0) { Erro 'Não foi possível enviar a página de teste. Clique primeiro em "Não está imprimindo".'; return $false }
    Info 'Página de teste enviada. Conferindo se ela saiu do computador (até um minuto)...'
    $limite = (Get-Date).AddSeconds(60)
    $novos = @()
    while ((Get-Date) -lt $limite) {
        $novos = @(Fila-De $nome | Where-Object { $antes -notcontains $_.Id })
        if ($novos.Count -eq 0) { break }
        foreach ($x in 1..10) { Start-Sleep -Milliseconds 100; Respirar }
    }
    if ($novos.Count -eq 0) {
        Ok "A página de teste saiu do computador e foi para ""$nome""."
        return $true
    }
    Erro "A página de teste ficou parada no computador ($(Status-Simples $novos[0].JobStatus)): ""$nome"" não está recebendo."
    Registrar "Situação de ""$nome"": driver $((Get-Printer -Name $nome).DriverName), porta $((Get-Printer -Name $nome).PortName)."
    Explicar-Folha-Parada (Get-Printer -Name $nome)
    return $false
}

# Passos simples para quando a folha não sai do computador
function Explicar-Folha-Parada($p) {
    $msg = "A página de teste ficou parada no computador. Isso quer dizer que a impressora não está recebendo o que o computador envia.`n`n"
    $msg += "1. Veja se a impressora está ligada, com papel e com a luz do Wi-Fi acesa.`n"
    if ("$($p.Name) $($p.DriverName)" -match '(?i)epson') {
        $msg += "2. Coloque papel e segure o botão de rede (Wi-Fi) da impressora por 7 segundos. Vai sair uma folha com o nome do Wi-Fi e o endereço (IP) dela. Se nem essa folha sair, o problema está na própria impressora.`n"
    } else {
        $msg += "2. Imprima pela própria impressora a folha de configuração da rede (veja no manual). Ela mostra o nome do Wi-Fi e o endereço (IP) dela.`n"
    }
    $msg += "3. Confira se o computador está nesse mesmo Wi-Fi.`n"
    if ($p.PortName -like 'WSD*' -or (Driver-Pede-IPP $p)) {
        $site = 'site do fabricante'
        if ("$($p.Name) $($p.DriverName)" -match '(?i)epson') { $site = 'site epson.com.br (procure o modelo e baixe o "Pacote de Drivers e Utilitários")' }
        $msg += "4. Esta impressora está instalada com o driver genérico do Windows, que costuma travar. Instale o driver do fabricante pelo $site e escolha a conexão Wi-Fi.`n"
    }
    $msg += "`nDepois, clique novamente em ""Não está imprimindo""."
    Avisar $msg
}

# ============================================================
#   PÁGINA DE TESTE
# ============================================================
function Pagina-Teste {
    Titulo 'Página de teste'
    $p = Escolher-Impressora 'Em qual impressora imprimir a página de teste?'
    if (-not $p) { return }
    if (Enviar-Teste $p.Name) {
        Avisar "A página de teste saiu do computador e foi para a impressora.`n`nSe ela for impressa, está tudo certo.`nSe não sair papel, veja se a impressora está com papel, tinta e sem luz piscando."
    }
}

# ============================================================
#   IMPRESSORA PRINCIPAL
# ============================================================
function Escolher-Principal {
    Titulo 'Impressora principal'
    $p = Escolher-Impressora 'Qual é a sua impressora principal? Ela sempre volta a ser a padrão.'
    if (-not $p) { return }
    Set-Content -Path $ArqPrincipal -Value $p.Name
    if (Definir-Padrao $p.Name) { Ok """$($p.Name)"" agora é a impressora padrão." }
}

# ============================================================
#   LIGAR PELO IP
# ============================================================
function Ligar-Por-IP {
    Titulo 'Ligar impressora Wi-Fi pelo endereço IP'
    Info 'A conexão direta pelo IP evita que a impressora desapareça da rede.'
    Info 'Para encontrar o IP, procure "Rede" ou "Wi-Fi" no painel da impressora'
    Info 'e imprima o relatório de rede.'

    $p = Escolher-Impressora 'Qual impressora você quer ligar pelo IP?'
    if (-not $p) { return }
    $ip = (Pedir-Texto "Digite o IP da impressora ""$($p.Name)""`n(exemplo: 192.168.0.25)").Trim()
    if (-not $ip) { return }
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { Erro 'O IP digitado não parece correto. Verifique e tente novamente.'; return }

    Info 'Testando...'
    if (-not (Responde $ip)) {
        Aviso 'A impressora não respondeu nesse IP.'
        if (-not (Perguntar "A impressora não respondeu no IP $ip.`n`nDeseja configurar mesmo assim?")) { return }
    } else { Ok 'A impressora respondeu.' }

    if (Driver-Pede-IPP $p) {
        # Driver universal do Windows: só imprime pela conexão IPP (pela direta, sairiam símbolos estranhos)
        Info 'Esta impressora usa o driver universal do Windows. Ligando pela conexão certa para ele...'
        $ligou = Trocar-IP $p $ip
        Restart-Service Spooler -Force
        Start-Sleep -Seconds 3; Respirar
    } else {
        $nomePorta = "IP_$ip"
        if (-not (Get-PrinterPort -Name $nomePorta)) { Add-PrinterPort -Name $nomePorta -PrinterHostAddress $ip }
        if (-not (Get-PrinterPort -Name $nomePorta)) { Erro 'Não foi possível criar a conexão pelo IP.'; return }
        Desligar-SNMP $nomePorta | Out-Null
        Set-Printer -Name $p.Name -PortName $nomePorta
        Restart-Service Spooler -Force
        Start-Sleep -Seconds 3; Respirar
        $ligou = ((Get-Printer -Name $p.Name).PortName -eq $nomePorta)
    }
    if ($ligou) {
        Ok """$($p.Name)"" agora está ligada direto pelo IP $ip."
        Lembrar-MAC $p.Name $ip
        Info 'Se o roteador trocar o IP, o programa encontrará a impressora novamente.'
        if ("$($p.Name) $($p.DriverName)" -match '(?i)epson') {
            if (Perguntar ("Para que o IP não mude mais, é possível fixá-lo na própria Epson:`n`n" +
                    "na página de configuração da impressora, acesse Rede > TCP/IP, troque `"Automático`" por `"Manual`" e mantenha o mesmo IP.`n" +
                    "(Se for pedida uma senha, normalmente é o número de série, que está na etiqueta da Epson.)`n`nDeseja abrir a página de configuração agora?")) {
                Start-Process "http://$ip"
            }
        }
    } else { Erro 'Não foi possível trocar a conexão da impressora.' }
}

# ============================================================
#   CORREÇÕES PERMANENTES
# ============================================================
function Correcoes-Permanentes {
    Titulo 'Aplicando correções permanentes'

    Set-Service -Name Spooler -StartupType Automatic
    sc.exe failure Spooler reset= 86400 actions= restart/5000/restart/10000/restart/30000 | Out-Null
    Ok 'O serviço de impressão será reiniciado sozinho se travar.'

    Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows' -Name 'LegacyDefaultPrinterMode' -Value 1 -Type DWord
    Ok 'O Windows não trocará mais a impressora padrão por conta própria.'

    $usb = '2a737441-1930-4402-8d77-b2bebba308a3'
    $sus = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
    powercfg /setacvalueindex SCHEME_CURRENT $usb $sus 0 | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT $usb $sus 0 | Out-Null
    powercfg /setactive SCHEME_CURRENT | Out-Null
    $hubs = @(Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable | Where-Object { $_.InstanceName -match '^USB\\' -and $_.Enable })
    foreach ($h in $hubs) { $h | Set-CimInstance -Property @{ Enable = $false } }
    Ok 'As portas USB não entrarão mais em economia de energia, o que evita a desconexão da impressora.'

    $n = 0
    foreach ($p in Get-Impressoras) {
        $porta = Get-PrinterPort -Name $p.PortName
        if ($porta.PrinterHostAddress -and (Desligar-SNMP $p.PortName)) { $n++ }
    }
    if ($n -gt 0) { Ok 'A impressora Wi-Fi não aparecerá mais como "offline" por engano.' }

    Restart-Service Spooler -Force
    Info ''
    Info 'Pronto. Reinicie o computador uma vez para concluir os ajustes.'
}

# ============================================================
#   PROCURAR E INSTALAR
# ============================================================
function Procurar-Driver($modelo) {
    if (-not $modelo) { return $null }
    $limpo = ($modelo -replace '(?i)\b(series|printer|impressora)\b', '').Trim()
    $drivers = @(Get-PrinterDriver | ForEach-Object { $_.Name })
    # 1º pelo nome inteiro; 2º pelo código do modelo (ex.: "L3250"), que é o que importa
    $ja = $drivers | Where-Object { $_ -like "*$limpo*" } | Select-Object -First 1
    if ($ja) { return $ja }
    $codigo = $null
    if ($modelo -match '([A-Za-z]{1,4}-?\d{3,5}[A-Za-z]?)') { $codigo = $Matches[1] }
    if ($codigo) {
        $marca = Marca-Da-Impressora ([pscustomobject]@{ Name = $modelo; DriverName = '' })
        $ja = $drivers | Where-Object { $_ -match "(?i)\b$([regex]::Escape($codigo))\b" -and (-not $marca -or $_ -match "(?i)$marca") } | Select-Object -First 1
        if ($ja) { return $ja }
    }
    # 3º driver que já vem guardado no Windows
    foreach ($nome in @($modelo, $limpo, "$limpo Series", "$limpo PCL 6", "$limpo PCL6", "$limpo PS", "$limpo Class Driver")) {
        Add-PrinterDriver -Name $nome
        if (Get-PrinterDriver -Name $nome) { return $nome }
        Respirar
    }
    return $null
}

# Espera a impressora aparecer (a instalação pelo driver universal pode levar alguns segundos)
function Esperar-Impressora($nome, $segundos = 40) {
    $limite = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $limite) {
        if (Get-Printer -Name $nome -ErrorAction Ignore) { return $true }
        foreach ($x in 1..5) { Start-Sleep -Milliseconds 100; Respirar }
    }
    return [bool](Get-Printer -Name $nome -ErrorAction Ignore)
}

# Guarda o motivo técnico de uma falha (para descobrir o que deu errado)
function Anotar-Falha($etapa, $erros = $null) {
    $msg = $null
    if ($erros -and @($erros).Count -gt 0) { $msg = (@($erros) | ForEach-Object { $_.Exception.Message }) -join ' | ' }
    else { $msg = 'o Windows não informou erro, mas a impressora não apareceu na lista' }
    if (-not $msg) { $msg = 'sem detalhe do Windows' }
    Registrar "FALHA ($etapa): $msg"
    Escrever "     ($($etapa): $msg)" $script:Cor.Suave
}

function Nome-Livre($nome) {
    $final = $nome; $n = 2
    while (Get-Printer -Name $final) { $final = "$nome ($n)"; $n++ }
    return $final
}

# ============================================================
#   INSTALAR COM AS FERRAMENTAS DO WINDOWS
#   (o mesmo mecanismo da tela "Adicionar impressora", que baixa o driver pelo Windows Update)
# ============================================================
function Preparar-WinRT {
    if ($script:WinRTPronto) { return $true }
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Devices.Enumeration.DeviceInformation,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
        $null = [Windows.Devices.Enumeration.DeviceInformationCollection,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
        $null = [Windows.Devices.Enumeration.DeviceInformationKind,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
        $null = [Windows.Devices.Enumeration.DevicePairingResult,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
        $script:AsTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
        $script:WinRTPronto = [bool]$script:AsTask
    } catch { $script:WinRTPronto = $false; Registrar "Ferramentas do Windows indisponíveis: $($_.Exception.Message)" }
    return $script:WinRTPronto
}

# Espera uma operação do Windows terminar, sem travar a janela
function Esperar-WinRT($operacao, [Type]$tipo, $segundos = 30) {
    $tarefa = $script:AsTask.MakeGenericMethod($tipo).Invoke($null, @($operacao))
    $limite = (Get-Date).AddSeconds($segundos)
    while (-not $tarefa.IsCompleted -and (Get-Date) -lt $limite) { Start-Sleep -Milliseconds 100; Respirar }
    if ($tarefa.IsCompleted -and -not $tarefa.IsFaulted) { return $tarefa.Result }
    if ($tarefa.IsFaulted) { Registrar "Ferramenta do Windows falhou: $($tarefa.Exception.InnerException.Message)" }
    return $null
}

# Espera aparecer uma impressora que não estava na lista antes
function Esperar-Nova-Impressora($antes, $segundos) {
    $limite = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $limite) {
        $nova = Get-Printer -ErrorAction Ignore | Where-Object { $antes -notcontains $_.Name -and $_.Name -notmatch $script:FiltroVirtual } | Select-Object -First 1
        if ($nova) { return $nova }
        foreach ($x in 1..10) { Start-Sleep -Milliseconds 100; Respirar }
    }
    return $null
}

# Depois que o Windows instala: troca a conexão instável (WSD) pela conexão direta, quando o driver permite
function Finalizar-Instalacao-Windows($p, $ip) {
    if (-not $p) { return $null }
    Ok "O Windows instalou ""$($p.Name)"" (driver: $($p.DriverName))."
    if ($ip -and $p.PortName -like 'WSD*' -and "$($p.DriverName)" -notmatch '(?i)IPP|Mopria') {
        Info 'Trocando para a conexão direta pelo endereço, que é mais estável...'
        if (Trocar-IP $p $ip) { Ok "Conexão ajustada para o endereço $ip." }
    }
    if ($ip) { Lembrar-MAC $p.Name $ip }
    return $p.Name
}

# Pede ao Windows para encontrar e adicionar a impressora (pareamento automático)
function Instalar-Pelo-Windows($achada) {
    if (-not (Preparar-WinRT)) { return $null }
    Info 'Pedindo ao Windows para encontrar e adicionar a impressora (pode levar até dois minutos)...'
    $codigo = $null
    if ("$($achada.Modelo) $($achada.Nome)" -match '([A-Za-z]{1,4}-?\d{3,5}[A-Za-z]?)') { $codigo = $Matches[1] }
    $props = New-Object 'System.Collections.Generic.List[string]'
    $props.Add('System.Devices.Aep.DeviceAddress'); $props.Add('System.Devices.Aep.IsPaired'); $props.Add('System.Devices.Aep.ProtocolId')
    # Impressoras de rede anunciadas pelo modo WSD (o que a tela "Adicionar impressora" usa)
    $aqs = 'System.Devices.Aep.ProtocolId:="{782232aa-a2f9-4993-971b-aedc551346b0}"'
    $lista = Esperar-WinRT ([Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($aqs, $props,
        [Windows.Devices.Enumeration.DeviceInformationKind]::AssociationEndpoint)) ([Windows.Devices.Enumeration.DeviceInformationCollection]) 25
    if (-not $lista) { Info 'O Windows não encontrou impressoras pela rede.'; return $null }

    $alvo = $null
    foreach ($d in $lista) {
        $endereco = "$($d.Properties['System.Devices.Aep.DeviceAddress'])"
        if ($achada.Ip -and $endereco -match [regex]::Escape($achada.Ip)) { $alvo = $d; break }
        if (-not $alvo -and $codigo -and $d.Name -match "(?i)\b$([regex]::Escape($codigo))\b") { $alvo = $d }
    }
    if (-not $alvo) { Info 'O Windows não encontrou esta impressora pela rede.'; return $null }
    Info "O Windows encontrou ""$($alvo.Name)"". Adicionando..."
    Registrar "Pareamento pelo Windows: $($alvo.Name) ($($alvo.Properties['System.Devices.Aep.DeviceAddress']))"

    $antes = @(Get-Printer -ErrorAction Ignore | ForEach-Object { $_.Name })
    if (-not $alvo.Pairing.IsPaired) {
        $resultado = Esperar-WinRT ($alvo.Pairing.PairAsync()) ([Windows.Devices.Enumeration.DevicePairingResult]) 120
        if ($resultado) { Registrar "Pareamento: $($resultado.Status)" }
        if (-not $resultado -or "$($resultado.Status)" -notmatch 'Paired|AlreadyPaired') {
            Anotar-Falha 'ferramenta do Windows' @([pscustomobject]@{ Exception = [pscustomobject]@{ Message = "o Windows respondeu: $($resultado.Status)" } })
            return $null
        }
    }
    Info 'Esperando o Windows terminar de instalar o driver...'
    $nova = Esperar-Nova-Impressora $antes 120
    if (-not $nova) {
        # Já estava pareada: procura pelo modelo
        if ($codigo) { $nova = Get-Printer -ErrorAction Ignore | Where-Object { $_.Name -match "(?i)\b$([regex]::Escape($codigo))\b" -and $antes -notcontains $_.Name } | Select-Object -First 1 }
    }
    if (-not $nova) { Anotar-Falha 'ferramenta do Windows' @([pscustomobject]@{ Exception = [pscustomobject]@{ Message = 'pareou, mas a impressora não apareceu na lista' } }); return $null }
    return (Finalizar-Instalacao-Windows $nova $achada.Ip)
}

function Instalar-Rede($achada) {
    $ip = $achada.Ip
    $nome = Nome-Livre $achada.Nome
    Info "Instalando ""$nome"" (IP $ip)..."
    Registrar "Instalando ""$nome"" no IP $ip (portas abertas: $($achada.Portas -join ', '); modelo: $($achada.Modelo))"

    # 1) Driver do fabricante, se o Windows já tiver
    $driver = Procurar-Driver $achada.Modelo
    if ($driver -and ($achada.Portas -contains 9100)) {
        Info "Usando o driver ""$driver""..."
        $Error.Clear()
        $nomePorta = "IP_$ip"
        $errosInst = @()
        if (-not (Get-PrinterPort -Name $nomePorta -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $nomePorta -PrinterHostAddress $ip -ErrorVariable +errosInst }
        Desligar-SNMP $nomePorta | Out-Null
        Add-Printer -Name $nome -DriverName $driver -PortName $nomePorta -ErrorVariable +errosInst
        if (Esperar-Impressora $nome 15) { Ok "Instalada com o driver do fabricante ($driver)."; Lembrar-MAC $nome $ip; return $nome }
        Anotar-Falha 'driver do fabricante' $errosInst
    } elseif (-not $driver) {
        Info 'O driver do fabricante não está neste computador.'
        $marcaDrv = Marca-Da-Impressora ([pscustomobject]@{ Name = "$($achada.Modelo) $($achada.Nome)"; DriverName = '' })
        if ($marcaDrv) {
            $daMarca = @(Get-PrinterDriver -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "(?i)$marcaDrv" } | ForEach-Object { $_.Name })
            Registrar "Drivers $marcaDrv neste computador: $(if ($daMarca) { $daMarca -join '; ' } else { 'nenhum' })"
        }
    } elseif (-not ($achada.Portas -contains 9100)) {
        Info "Achei o driver ""$driver"", mas a impressora não aceita impressão direta pela porta 9100."
    }

    # 2) Ferramentas do próprio Windows (como na tela "Adicionar impressora")
    $peloWindows = Instalar-Pelo-Windows $achada
    if ($peloWindows) { return $peloWindows }

    # 3) Driver universal do Windows (IPP): funciona com a maioria das impressoras atuais
    if ($achada.Portas -contains 631) {
        Info 'Tentando o driver universal do Windows (pode levar até um minuto)...'
        foreach ($url in @("http://$($ip):631/ipp/print", "http://$($ip):631/ipp", "http://$($ip):631/ipp/printer")) {
            $errosIpp = @()
            Add-Printer -Name $nome -IppURL $url -ErrorVariable +errosIpp
            if (Esperar-Impressora $nome 25) { Ok 'Instalada com o driver universal do Windows.'; Lembrar-MAC $nome $ip; return $nome }
            Anotar-Falha "driver universal ($url)" $errosIpp
        }
    }

    # 4) Driver universal PCL6 (só laser; Epson jato de tinta não usa)
    if ($achada.Portas -contains 9100 -and "$($achada.Nome) $($achada.Modelo)" -notmatch '(?i)epson') {
        $Error.Clear()
        Add-PrinterDriver -Name 'Microsoft PCL6 Class Driver'
        if (Get-PrinterDriver -Name 'Microsoft PCL6 Class Driver') {
            $nomePorta = "IP_$ip"
            if (-not (Get-PrinterPort -Name $nomePorta)) { Add-PrinterPort -Name $nomePorta -PrinterHostAddress $ip }
            Desligar-SNMP $nomePorta | Out-Null
            Add-Printer -Name $nome -DriverName 'Microsoft PCL6 Class Driver' -PortName $nomePorta
            if (Esperar-Impressora $nome 15) {
                Ok 'Instalada com o driver universal PCL6.'
                Aviso 'Se a impressão sair com símbolos estranhos, instale o driver do fabricante.'
                Lembrar-MAC $nome $ip
                return $nome
            }
        }
        Anotar-Falha 'driver PCL6'
    }
    return $null
}

function Instalar-USB($achada) {
    Info 'Procurando o driver para a impressora USB...'
    pnputil.exe /scan-devices | Out-Null
    Start-Sleep -Seconds 3; Respirar
    $antes = @(Get-Printer | Select-Object -ExpandProperty Name)
    Atualizar-Drivers -SemPerguntar
    pnputil.exe /scan-devices | Out-Null
    Start-Sleep -Seconds 3; Respirar
    $nova = Get-Printer | Where-Object { $antes -notcontains $_.Name -and $_.PortName -like 'USB*' } | Select-Object -First 1
    if ($nova) { Ok """$($nova.Name)"" foi instalada."; return $nova.Name }
    if ((Get-PnpDevice -InstanceId $achada.Id).Status -eq 'OK') { Ok 'O driver foi instalado.' }
    return $null
}

function Sem-Driver($achada) {
    Erro 'Não foi possível instalar automaticamente.'
    $i = Escolher 'Não foi possível instalar sozinho. O que você deseja fazer?' @(
        'Usar a tela "Adicionar impressora" do Windows (eu acompanho e termino a configuração)',
        'Pesquisar o driver no site do fabricante') 'Continuar'
    if ($i -eq 0) {
        $antes = @(Get-Printer -ErrorAction Ignore | ForEach-Object { $_.Name })
        Start-Process 'ms-settings:printers'
        Avisar ("Vou abrir a tela de impressoras do Windows.`n`n" +
            "1. Clique em ""Adicionar dispositivo"".`n" +
            "2. Quando a impressora aparecer, clique em ""Adicionar dispositivo"" ao lado dela.`n" +
            "3. Aguarde o Windows terminar.`n`n" +
            "Pode deixar esta janela aberta: quando a impressora aparecer, eu termino a configuração.")
        Titulo 'Aguardando a impressora ser adicionada pela tela do Windows...'
        Info 'Você tem até cinco minutos. Pode usar a tela do Windows normalmente.'
        $nova = Esperar-Nova-Impressora $antes 300
        if (-not $nova) { Aviso 'Nenhuma impressora nova apareceu. Se precisar, clique novamente em "Instalar impressora".'; return }
        $nome = Finalizar-Instalacao-Windows $nova $achada.Ip
        if ($nome -and (Perguntar """$nome"" foi instalada.`n`nDeseja que ela seja a sua impressora principal?")) {
            Set-Content -Path $ArqPrincipal -Value $nome
            if (Definir-Padrao $nome) { Ok """$nome"" agora é a impressora padrão." }
        }
        if ($nome -and (Perguntar 'Deseja imprimir uma página de teste?')) {
            Enviar-Teste $nome | Out-Null
        }
    }
    elseif ($i -eq 1) {
        $termo = "driver $($achada.Nome) windows"
        if ("$($achada.Nome)" -match '(?i)epson') { $termo += ' site:epson.com.br' }
        Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($termo))
    }
}

# Botão "Instalar impressora": abre a tela de impressoras do Windows e acompanha
function Instalar-Pela-Tela-Windows {
    Titulo 'Instalar impressora pela tela do Windows'
    $antes = @(Get-Printer -ErrorAction Ignore | ForEach-Object { $_.Name })
    Start-Process 'ms-settings:printers'
    Info 'Abri a tela de impressoras do Windows.'
    Info '1. Clique em "Adicionar dispositivo" (ou "Adicionar uma impressora ou scanner").'
    Info '2. Quando a impressora aparecer, clique em "Adicionar dispositivo" ao lado dela.'
    Info '3. Aguarde o Windows terminar.'
    Info 'Pode usar a tela do Windows normalmente. Quando a impressora aparecer, eu aviso aqui.'
    $nova = Esperar-Nova-Impressora $antes 300
    if (-not $nova) { Info 'Nenhuma impressora nova apareceu nos últimos cinco minutos. Se precisar, clique novamente em "Instalar impressora".'; return }
    $nome = $nova.Name
    Ok """$nome"" foi instalada."
    Registrar """$nome"" foi instalada pela tela do Windows (driver: $($nova.DriverName))."
    if (Perguntar """$nome"" foi instalada.`n`nDeseja que ela seja a sua impressora principal?") {
        Set-Content -Path $ArqPrincipal -Value $nome
        if (Definir-Padrao $nome) { Ok """$nome"" agora é a impressora padrão." }
    }
    if (Perguntar 'Deseja imprimir uma página de teste?') {
        Enviar-Teste $nome | Out-Null
    }
}

function Procurar-Instalar {
    Titulo 'Procurando impressoras disponíveis'
    $achadas = New-Object System.Collections.ArrayList

    Info 'Procurando no cabo USB...'
    pnputil.exe /scan-devices | Out-Null
    Start-Sleep -Seconds 2; Respirar
    $usb = @(Get-PnpDevice -PresentOnly | Where-Object {
        ($_.InstanceId -like 'USBPRINT\*' -or $_.Class -eq 'Printer') -and $_.Status -ne 'OK' })
    foreach ($u in $usb) {
        $nm = $u.FriendlyName; if (-not $nm) { $nm = 'Impressora USB sem driver' }
        [void]$achadas.Add([pscustomobject]@{ Tipo = 'USB'; Nome = $nm; Modelo = $u.FriendlyName; Ip = $null; Portas = @(); Instalada = $false; Id = $u.InstanceId })
    }

    Info 'Procurando na rede Wi-Fi (cerca de dez segundos)...'
    $instaladas = @(Get-Printer)
    $ipsInstalados = @($instaladas | ForEach-Object { IP-Da-Impressora $_ })
    foreach ($r in Procurar-Rede) {
        $modelo = Modelo-Impressora $r.Ip
        $nm = $modelo; if (-not $nm) { $nm = "Impressora no IP $($r.Ip)" }
        $ja = $ipsInstalados -contains $r.Ip
        if (-not $ja -and $modelo) { $ja = [bool]($instaladas | Where-Object { $_.Name -like "*$modelo*" }) }
        [void]$achadas.Add([pscustomobject]@{ Tipo = 'Wi-Fi'; Nome = $nm; Modelo = $modelo; Ip = $r.Ip; Portas = $r.Portas; Instalada = $ja; Id = $null })
    }

    if ($achadas.Count -eq 0) {
        Aviso 'Não encontrei nenhuma impressora disponível.'
        $script:DicaRede = $null
        $dica = Dica-Rede
        Info $dica
        Avisar ("Não encontrei nenhuma impressora.`n`n" +
            "1. Veja se a impressora está ligada e com a luz do Wi-Fi acesa.`n" +
            "2. $dica`n" +
            "3. Se for impressora de cabo USB, confira se o cabo está bem encaixado nas duas pontas.`n`n" +
            "Depois, clique novamente em ""Instalar impressora"".")
        return
    }
    Ok "Encontrei $($achadas.Count) impressora(s)."

    $textos = foreach ($a in $achadas) {
        $onde = $a.Tipo; if ($a.Ip) { $onde = "Wi-Fi, IP $($a.Ip)" }
        $estado = 'não instalada'; if ($a.Instalada) { $estado = 'já instalada' }
        "$($a.Nome)   ·   $onde   ·   $estado"
    }
    $n = Escolher 'Estas impressoras foram encontradas. Qual delas você deseja instalar?' $textos 'Instalar'
    if ($n -lt 0) { return }
    $escolhida = $achadas[$n]
    if ($escolhida.Instalada -and -not (Perguntar 'Esta impressora parece já estar instalada. Deseja instalá-la novamente?')) { return }
    if ($escolhida.Tipo -eq 'Wi-Fi' -and -not $escolhida.Modelo) {
        $dig = (Pedir-Texto 'Não foi possível identificar o modelo desta impressora. Digite o modelo (por exemplo, Epson L3250):').Trim()
        if ($dig) { $escolhida.Modelo = $dig; $escolhida.Nome = $dig }
    }

    Info ''
    if ($escolhida.Tipo -eq 'USB') { $instalada = Instalar-USB $escolhida }
    else { $instalada = Instalar-Rede $escolhida }

    if (-not $instalada) {
        if ($escolhida.Tipo -eq 'USB' -and (Get-PnpDevice -InstanceId $escolhida.Id).Status -eq 'OK') { return }
        Sem-Driver $escolhida
        return
    }

    if (Perguntar """$instalada"" foi instalada.`n`nDeseja que ela seja a sua impressora principal?") {
        Set-Content -Path $ArqPrincipal -Value $instalada
        if (Definir-Padrao $instalada) { Ok """$instalada"" agora é a impressora padrão." }
    }
    if (Perguntar 'Deseja imprimir uma página de teste?') {
        Enviar-Teste $instalada | Out-Null
    }
}

# ============================================================
#   ATUALIZAR DRIVERS (Windows Update)
# ============================================================
$script:BuscaWU = {
    param($instalarIds)
    $saida = @{ Erro = $null; Lista = @(); Resultado = $null; Reiniciar = $false }
    try {
        $sessao = New-Object -ComObject Microsoft.Update.Session
        $busca = $sessao.CreateUpdateSearcher()
        $busca.ServerSelection = 2
        $busca.Online = $true
        $res = $busca.Search("IsInstalled=0 and Type='Driver'")
        $colecao = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $res.Updates) {
            if ("$($u.DriverClass)" -match 'Printer' -or $u.Title -match '(?i)print|impress') {
                $saida.Lista += [pscustomobject]@{ Titulo = $u.Title; Id = $u.Identity.UpdateID }
                if ($instalarIds -and ($instalarIds -contains $u.Identity.UpdateID)) {
                    if (-not $u.EulaAccepted) { $u.AcceptEula() }
                    [void]$colecao.Add($u)
                }
            }
        }
        if ($colecao.Count -gt 0) {
            $baixar = $sessao.CreateUpdateDownloader(); $baixar.Updates = $colecao; [void]$baixar.Download()
            $instalador = $sessao.CreateUpdateInstaller(); $instalador.Updates = $colecao
            $r = $instalador.Install()
            $saida.Resultado = $r.ResultCode
            $saida.Reiniciar = $r.RebootRequired
        }
    } catch { $saida.Erro = $_.Exception.Message }
    [pscustomobject]$saida
}

function Atualizar-Drivers([switch]$SemPerguntar) {
    Titulo 'Procurando drivers de impressora no Windows Update'
    Info 'Isso pode levar alguns minutos. Mantenha a janela aberta.'
    $r = Esperar-Job (Start-Job -ScriptBlock $script:BuscaWU -ArgumentList (, @()))
    if (-not $r -or $r.Erro) { Erro 'Não foi possível acessar o Windows Update. Verifique a conexão com a internet.'; return }
    $lista = @($r.Lista)
    if ($lista.Count -eq 0) { Ok 'Nenhuma atualização de impressora pendente: está tudo em dia.'; return }

    foreach ($u in $lista) { Info "• $($u.Titulo)" }
    if (-not $SemPerguntar) {
        $nomes = ($lista | ForEach-Object { "• $($_.Titulo)" }) -join "`n"
        if (-not (Perguntar "Foram encontradas estas atualizações:`n`n$nomes`n`nDeseja baixar e instalar?")) { return }
    }
    Info 'Baixando e instalando...'
    $ids = @($lista | ForEach-Object { $_.Id })
    $r2 = Esperar-Job (Start-Job -ScriptBlock $script:BuscaWU -ArgumentList (, $ids))
    if ($r2.Resultado -eq 2 -or $r2.Resultado -eq 3) { Ok 'Os drivers foram atualizados.' }
    else { Erro 'Não foi possível concluir a instalação. Tente novamente mais tarde.' }
    if ($r2.Reiniciar) { Aviso 'Reinicie o computador para terminar.' }
}

# ============================================================
#   MANUTENÇÃO (teste dos jatos, limpeza, alinhamento)
# ============================================================
$script:CodigoRaw = @'
using System;
using System.Runtime.InteropServices;
public static class ImpressoraRaw {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public class DOCINFO {
        [MarshalAs(UnmanagedType.LPWStr)] public string pDocName;
        [MarshalAs(UnmanagedType.LPWStr)] public string pOutputFile;
        [MarshalAs(UnmanagedType.LPWStr)] public string pDataType;
    }
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool OpenPrinter(string nome, out IntPtr h, IntPtr padrao);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool ClosePrinter(IntPtr h);
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)] static extern int StartDocPrinter(IntPtr h, int nivel, [In] DOCINFO di);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool EndDocPrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool StartPagePrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool EndPagePrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool WritePrinter(IntPtr h, byte[] dados, int tamanho, out int escritos);
    public static bool Enviar(string impressora, byte[] dados) {
        IntPtr h;
        if (!OpenPrinter(impressora, out h, IntPtr.Zero)) return false;
        bool ok = false;
        try {
            DOCINFO di = new DOCINFO();
            di.pDocName = "Manutencao da impressora";
            di.pDataType = "RAW";
            if (StartDocPrinter(h, 1, di) > 0) {
                if (StartPagePrinter(h)) {
                    int escritos;
                    ok = WritePrinter(h, dados, dados.Length, out escritos) && escritos == dados.Length;
                    EndPagePrinter(h);
                }
                EndDocPrinter(h);
            }
        } finally { ClosePrinter(h); }
        return ok;
    }
}
'@

# Monta o comando de manutenção da Epson ("NC" = teste dos jatos, "CH" = limpeza)
function Comando-Epson($cmd) {
    $b = New-Object System.Collections.Generic.List[byte]
    $b.AddRange([byte[]](0x00, 0x00, 0x00, 0x1B, 0x01))
    $b.AddRange([Text.Encoding]::ASCII.GetBytes("@EJL 1284.4`n@EJL     `n"))
    $b.AddRange([byte[]](0x1B, 0x40, 0x1B, 0x28, 0x52, 0x08, 0x00, 0x00))
    $b.AddRange([Text.Encoding]::ASCII.GetBytes('REMOTE1'))
    $b.AddRange([Text.Encoding]::ASCII.GetBytes($cmd))
    $b.AddRange([byte[]](0x02, 0x00, 0x00, 0x00))
    $b.AddRange([byte[]](0x1B, 0x00, 0x00, 0x00))
    return , $b.ToArray()
}

function Enviar-Comando($p, $cmd) {
    $dados = Comando-Epson $cmd
    # 1º direto pelo Wi-Fi
    $ip = IP-Da-Impressora $p
    if ($ip) {
        $cli = New-Object System.Net.Sockets.TcpClient
        try {
            $t = $cli.ConnectAsync($ip, 9100)
            if ($t.Wait(3000) -and $cli.Connected) {
                $s = $cli.GetStream()
                $s.Write($dados, 0, $dados.Length)
                $s.Flush()
                Start-Sleep -Milliseconds 500
                return $true
            }
        } catch { } finally { $cli.Close() }
    }
    # 2º pelo Windows (serve para USB)
    if (-not ('ImpressoraRaw' -as [type])) { Add-Type -TypeDefinition $script:CodigoRaw }
    if ('ImpressoraRaw' -as [type]) { return [ImpressoraRaw]::Enviar($p.Name, $dados) }
    return $false
}

function Tem-Driver-Epson($p) { return ("$($p.DriverName)" -match '(?i)epson') }

function Marca-Da-Impressora($p) {
    $t = "$($p.Name) $($p.DriverName)"
    if ($t -match '(?i)epson') { return 'Epson' }
    if ($t -match '(?i)\bhp\b|hewlett|deskjet|officejet|laserjet|envy|smart tank|photosmart') { return 'HP' }
    if ($t -match '(?i)canon|pixma|maxify|imageclass') { return 'Canon' }
    if ($t -match '(?i)brother') { return 'Brother' }
    if ($t -match '(?i)samsung') { return 'Samsung' }
    if ($t -match '(?i)lexmark') { return 'Lexmark' }
    if ($t -match '(?i)xerox') { return 'Xerox' }
    if ($t -match '(?i)ricoh') { return 'Ricoh' }
    if ($t -match '(?i)kyocera') { return 'Kyocera' }
    return ''
}

function E-Laser($p) {
    return ("$($p.Name) $($p.DriverName)" -match '(?i)laser|MFC-L|HL-L|DCP-L|ECOSYS|SL-M\d|Xpress|Phaser|imageCLASS|PCL ?6')
}

function Driver-Generico($p) {
    return ("$($p.DriverName)" -match '(?i)Microsoft IPP|Microsoft PCL|Mopria|Generic|Genérico')
}

# Abre (ou explica) onde fica a manutenção, de acordo com a marca
function Abrir-Tela-Fabricante($p, $tipo) {
    $marca = Marca-Da-Impressora $p
    $nomes = @{ teste = 'Verificação dos jatos'; limpar = 'Limpeza do cabeçote'; alinhar = 'Alinhamento do cabeçote' }
    if ($marca -eq 'Canon') { $nomes = @{ teste = 'Verificação dos injetores'; limpar = 'Limpeza'; alinhar = 'Alinhamento do cabeçote de impressão' } }
    $descr = @{ teste = 'o teste dos jatos'; limpar = 'a limpeza'; alinhar = 'o alinhamento' }
    $passo = $nomes[$tipo]
    $ip = IP-Da-Impressora $p

    if ($marca -eq 'HP') {
        $msg = "Nas impressoras HP, $($descr[$tipo]) fica em um destes lugares:`n`n" +
            "• No aplicativo HP Smart: Configurações da impressora > Ferramentas ou Qualidade de impressão.`n" +
            "• Na tela da própria impressora: Configurações > Ferramentas (ou Manutenção)."
        if ($ip) {
            if (Perguntar ($msg + "`n`nDeseja abrir a página da impressora no navegador?`nNela, procure ""Ferramentas"" > ""Caixa de ferramentas de qualidade de impressão"".")) {
                Start-Process "http://$ip"
            }
        } else { Avisar $msg }
        return
    }
    if ($marca -eq 'Brother') {
        Avisar ("Nas impressoras Brother, essa manutenção é feita pelo painel da própria impressora:`n`n" +
            "procure o menu ""Tinta"" ou ""Manutenção"" e escolha ""Limpeza"", ""Teste de impressão"" ou ""Alinhamento"".")
        return
    }
    if (Driver-Generico $p) {
        $msg = """$($p.Name)"" está instalada com o programa genérico do Windows, que não tem as ferramentas de manutenção.`n`n" +
            "Você pode fazer $($descr[$tipo]) pelo painel da própria impressora (menu ""Manutenção"" ou ""Ferramentas""), " +
            "ou instalar o programa (driver) do fabricante.`n`nDeseja procurar o driver na internet?"
        if (Perguntar $msg) {
            $termo = "driver $($p.Name) windows"
            if ($marca -eq 'Epson') { $termo += ' site:epson.com.br' }
            Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($termo))
        }
        return
    }

    $aba = '"Manutenção"'
    if ($marca -ne 'Epson' -and $marca -ne 'Canon') { $aba = '"Manutenção", "Serviços" ou "Ferramentas"' }
    Avisar ("Vou abrir a janela de configurações da impressora.`n`n" +
        "1. Clique na aba $aba, no alto da janela.`n" +
        "2. Clique em ""$passo"".`n" +
        "3. Siga as instruções exibidas na tela.`n`n" +
        "Se não encontrar a opção, procure-a no painel da própria impressora.")
    Start-Process rundll32.exe -ArgumentList "printui.dll,PrintUIEntry /e /n `"$($p.Name)`""
}

function Desenhar-Teste($g, $largura) {
    $g.SmoothingMode = 'AntiAlias'
    $cores = @((Cor 40 40 40), (Cor 0 170 220), (Cor 220 0 140), (Cor 240 200 0))
    $fonte = Fonte $script:Tam.Detalhe -Negrito
    $metade = [int]($largura / 2)
    foreach ($lado in 0, 1) {
        $x0 = 20 + $lado * $metade
        for ($c = 0; $c -lt 4; $c++) {
            $caneta = New-Object System.Drawing.Pen($cores[$c], 2)
            for ($i = 0; $i -lt 9; $i++) {
                for ($j = 0; $j -lt 6; $j++) {
                    if ($lado -eq 1 -and (($c -eq 1 -and $i -in 2, 3, 6) -or ($c -eq 2 -and $j -in 1, 4 -and $i -ge 4))) { continue }
                    $x = $x0 + $c * 52 + $i * 5
                    $y = 30 + $j * 7
                    $g.DrawLine($caneta, $x, $y, $x + 3, $y + 5)
                }
            }
        }
        if ($lado -eq 0) { $g.DrawString('Está bom: linhas completas', $fonte, (New-Object System.Drawing.SolidBrush($script:Cor.Verde)), $x0, 82) }
        else { $g.DrawString('Precisa limpar: tem falhas', $fonte, (New-Object System.Drawing.SolidBrush($script:Cor.Vermelho)), $x0, 82) }
    }
}

function Teste-Jatos($p) {
    Titulo "Teste dos jatos de tinta - $($p.Name)"
    Info 'Coloque uma folha de papel comum na impressora.'
    $enviado = $false
    if ((Marca-Da-Impressora $p) -eq 'Epson') {
        Info 'Enviando o pedido de teste...'
        $enviado = Enviar-Comando $p 'NC'
    }
    if ($enviado) {
        Start-Sleep -Seconds 4; Respirar
        if (Perguntar 'A impressora começou a imprimir a folha de teste (com várias linhas coloridas)?') {
            Ok 'Folha de teste impressa.'
            Avisar ("Agora, observe a folha com atenção:`n`n" +
                "• Se todas as linhas estiverem completas, está tudo certo.`n" +
                "• Se faltarem partes das linhas em alguma cor, clique em ""Limpar o cabeçote"".")
            return
        }
    }
    if ((Marca-Da-Impressora $p) -eq 'Epson') { Aviso 'A impressora não aceitou o pedido direto. Será usado outro caminho.' }
    Abrir-Tela-Fabricante $p 'teste'
}

function Limpar-Cabecote($p) {
    Titulo "Limpeza do cabeçote - $($p.Name)"
    Info 'A limpeza consome um pouco de tinta; faça-a somente se o teste mostrar falhas.'
    $enviado = $false
    if ((Marca-Da-Impressora $p) -eq 'Epson') {
        if (-not (Perguntar ("A limpeza consome um pouco de tinta e leva cerca de dois minutos.`n`n" +
                "Faça-a somente se a folha de teste mostrar falhas.`nNão desligue a impressora durante a limpeza.`n`nDeseja começar a limpeza?"))) { return }
        $enviado = Enviar-Comando $p 'CH'
    }
    if ($enviado) {
        Start-Sleep -Seconds 6; Respirar
        if (Perguntar 'A impressora começou a fazer barulho? (Esse é o sinal de que a limpeza está acontecendo.)') {
            Ok 'Limpeza iniciada.'
            Avisar ("Aguarde até que a impressora fique em silêncio (cerca de dois minutos).`n`n" +
                "Depois, faça novamente o ""Teste dos jatos"" para conferir.`n`n" +
                "Se as falhas continuarem depois de três limpezas, deixe a impressora em repouso por " +
                "algumas horas (de preferência, durante a noite) e verifique se há tinta nos tanques ou cartuchos.")
            return
        }
    }
    if ((Marca-Da-Impressora $p) -eq 'Epson') { Aviso 'A impressora não aceitou o pedido direto. Será usado outro caminho.' }
    Abrir-Tela-Fabricante $p 'limpar'
}

function Alinhar-Cabecote($p) {
    Titulo "Alinhamento do cabeçote - $($p.Name)"
    Info 'O alinhamento pede para você escolher os melhores desenhos de uma folha,'
    Info 'por isso ele é feito pela ferramenta da própria impressora.'
    Abrir-Tela-Fabricante $p 'alinhar'
}

function Manutencao {
    $p = Escolher-Impressora 'Em qual impressora vamos fazer a manutenção?'
    if (-not $p) { return }
    if (E-Laser $p) {
        Titulo "Manutenção - $($p.Name)"
        Info 'Impressora a laser: não tem cabeçote de tinta para limpar.'
        Avisar ("""$($p.Name)"" é uma impressora a laser, que não tem cabeçote de tinta para limpar.`n`n" +
            "Se a impressão estiver saindo com listras, manchas ou muito clara:`n" +
            "1. Abra a tampa e retire o toner (o cartucho).`n" +
            "2. Balance-o devagar de um lado para o outro, cerca de cinco vezes.`n" +
            "3. Coloque-o de volta e feche a tampa.`n`n" +
            "Se o problema continuar, pode ser necessário trocar o toner.")
        return
    }
    $op = Escolher-Grande 'A impressão está falhando ou com listras?' 'Siga a ordem: primeiro o teste e, somente se necessário, a limpeza.' @(
        @{ T = '1.  Testar os jatos de tinta'; S = 'Imprime uma folha de teste. Consome pouca tinta.'; C = $script:Cor.Ceu;     I = '🔍'; V = 'teste' },
        @{ T = '2.  Limpar o cabeçote';        S = 'Somente se a folha de teste mostrar falhas. Consome tinta.'; C = $script:Cor.Lavanda; I = '✨'; V = 'limpar' },
        @{ T = '3.  Alinhar o cabeçote';       S = 'Se as letras saírem tortas, borradas ou duplicadas.'; C = $script:Cor.Pessego; I = '📐'; V = 'alinhar' }
    ) -Desenho { param($g, $w) Desenhar-Teste $g $w }
    switch ($op) {
        'teste'   { Teste-Jatos $p }
        'limpar'  { Limpar-Cabecote $p }
        'alinhar' { Alinhar-Cabecote $p }
    }
}

# ============================================================
#   QUALIDADE DA IMPRESSÃO
# ============================================================
$script:NsPsf = 'http://schemas.microsoft.com/windows/2003/08/printing/printschemaframework'
$script:NsPsk = 'http://schemas.microsoft.com/windows/2003/08/printing/printschemakeywords'

function Ler-Qualidade($p) {
    [xml]$x = (Get-PrintConfiguration -PrinterName $p.Name).PrintTicketXML
    if (-not $x) { return $null }
    $ns = New-Object System.Xml.XmlNamespaceManager($x.NameTable)
    $ns.AddNamespace('psf', $script:NsPsf)
    foreach ($f in $x.SelectNodes('//psf:Feature', $ns)) {
        if ($f.GetAttribute('name') -match 'PageOutputQuality$') {
            $o = $f.SelectSingleNode('psf:Option', $ns)
            if ($o) { return ($o.GetAttribute('name') -replace '^.*:', '') }
        }
    }
    return $null
}

function Gravar-Qualidade($p, $nivel) {
    [xml]$x = (Get-PrintConfiguration -PrinterName $p.Name).PrintTicketXML
    if (-not $x) { return $false }
    $ns = New-Object System.Xml.XmlNamespaceManager($x.NameTable)
    $ns.AddNamespace('psf', $script:NsPsf)
    $raiz = $x.DocumentElement
    $pPsf = $raiz.GetPrefixOfNamespace($script:NsPsf); if (-not $pPsf) { $pPsf = 'psf' }
    $pPsk = $raiz.GetPrefixOfNamespace($script:NsPsk)
    if (-not $pPsk) { $pPsk = 'psk'; $raiz.SetAttribute('xmlns:psk', $script:NsPsk) }
    $feat = $null
    foreach ($f in $x.SelectNodes('//psf:Feature', $ns)) { if ($f.GetAttribute('name') -match 'PageOutputQuality$') { $feat = $f } }
    if (-not $feat) {
        $feat = $x.CreateElement($pPsf, 'Feature', $script:NsPsf)
        $feat.SetAttribute('name', "$($pPsk):PageOutputQuality")
        [void]$raiz.AppendChild($feat)
    }
    $opt = $feat.SelectSingleNode('psf:Option', $ns)
    if (-not $opt) { $opt = $x.CreateElement($pPsf, 'Option', $script:NsPsf); [void]$feat.AppendChild($opt) }
    $opt.SetAttribute('name', "$($pPsk):$nivel")
    Set-PrintConfiguration -PrinterName $p.Name -PrintTicketXml $x.OuterXml
    return ((Ler-Qualidade $p) -eq $nivel)
}

function Qualidade {
    $p = Escolher-Impressora 'Para qual impressora você quer mudar a qualidade?'
    if (-not $p) { return }
    $atual = Ler-Qualidade $p
    $pb = -not (Get-PrintConfiguration -PrinterName $p.Name).Color
    $marca = @{ Draft = ''; Normal = ''; High = '' }
    if ($atual -and $marca.ContainsKey($atual)) { $marca[$atual] = '   (escolhida agora)' }
    $txtPB = 'Imprimir só em preto e branco'; $subPB = 'Economiza a tinta colorida. Bom para textos.'
    if ($pb) { $txtPB = 'Voltar a imprimir colorido'; $subPB = 'Agora está imprimindo só em preto e branco.' }

    $op = Escolher-Grande 'Qual qualidade de impressão você deseja?' "Vale para tudo o que imprimir na ""$($p.Name)""." @(
        @{ T = "Rápida$($marca.Draft)";            S = 'Mais rápida e consome menos tinta. Ideal para rascunhos.'; C = $script:Cor.Amarelo; I = '⚡'; V = 'Draft' },
        @{ T = "Normal$($marca.Normal)";           S = 'Para o dia a dia. Recomendada.';                        C = $script:Cor.Menta;   I = '👍'; V = 'Normal' },
        @{ T = "Caprichada$($marca.High)";         S = 'Para fotos e trabalhos importantes. Mais lenta.';       C = $script:Cor.Lavanda; I = '🌟'; V = 'High' },
        @{ T = $txtPB;                             S = $subPB;                                                  C = $script:Cor.Cinza;   I = '🖤'; V = 'pb' }
    )
    if (-not $op) { return }
    Titulo "Qualidade da impressão - $($p.Name)"
    if ($op -eq 'pb') {
        Set-PrintConfiguration -PrinterName $p.Name -Color:$pb
        $agoraPB = -not (Get-PrintConfiguration -PrinterName $p.Name).Color
        if ($agoraPB -ne $pb) {
            if ($agoraPB) { Ok 'Pronto. Agora a impressão será somente em preto e branco.' } else { Ok 'Pronto. A impressão voltou a ser colorida.' }
            return
        }
    } else {
        $nomes = @{ Draft = 'Rápida'; Normal = 'Normal'; High = 'Caprichada' }
        if (Gravar-Qualidade $p $op) { Ok "Pronto! A qualidade agora é ""$($nomes[$op])""."; return }
    }
    Aviso 'Esta impressora não permitiu a alteração por aqui. Será aberta a janela de configurações dela.'
    Avisar ("Vou abrir a janela de configurações da impressora.`n`n" +
        "Procure a opção ""Qualidade"" (na primeira aba), escolha a que quiser e clique em ""OK"".")
    Start-Process rundll32.exe -ArgumentList "printui.dll,PrintUIEntry /e /n `"$($p.Name)`""
}

# ============================================================
#   VIGIA EM SEGUNDO PLANO
# ============================================================
# Liga o vigia agora (perto do relógio), se ele ainda não estiver rodando
function Garantir-Vigia([switch]$Boasvindas) {
    $trava = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Global\ConsertarImpressoraVigia', [ref]$trava)) { $trava.Dispose(); return }
    $copia = $ArqInstalado
    Copiar-Para-Config
    $extra = ''
    if ($Boasvindas) { $extra = ' -Boasvindas' }
    Iniciar-Programa "-Vigiar$extra"
}

function Vigia-Ligado { Test-Path -LiteralPath (Join-Path $env:SystemRoot "System32\Tasks\$NomeTarefa") }

$ArqVigiaDesligado = Join-Path $PastaConfig 'vigia-desligado-pela-pessoa.txt'

# Guarda uma cópia do "Consertar Impressora.exe" na pasta do programa, para o vigia iniciar com o Windows.
# Só é chamada quando a pessoa liga o vigia (ou quando ele já estava ligado).
function Instalar-Exe {
    $origem = $script:ExeQueAbriu
    if ($origem -and (Test-Path -LiteralPath $origem) -and
        [IO.Path]::GetFullPath($origem) -ne [IO.Path]::GetFullPath($script:ExePrograma)) {
        try {
            $vOrigem = [Reflection.AssemblyName]::GetAssemblyName($origem).Version
            $vCopia = [version]'0.0'
            if (Test-Path -LiteralPath $script:ExePrograma) { $vCopia = [Reflection.AssemblyName]::GetAssemblyName($script:ExePrograma).Version }
            if ($vOrigem -gt $vCopia) { Copy-Item -LiteralPath $origem -Destination $script:ExePrograma -Force }
        } catch { }
    }
    return (Test-Path -LiteralPath $script:ExePrograma)
}

$DescricaoTarefa = 'Vigia do Consertar Impressora: mostra um ícone perto do relógio e confere as impressoras a cada dois minutos. ' +
    'Foi ligado pela pessoa no programa. Para desligar: abra o Consertar Impressora > Mais opções > Desligar o vigia.'

# Faz o vigia iniciar com o Windows (perto do relógio). Só é chamada com o "Sim" da pessoa.
function Registrar-Inicio {
    Copiar-Para-Config
    if (-not (Instalar-Exe)) {
        Registrar 'Não foi possível ligar o vigia: abra o programa pelo "Consertar Impressora.exe".'
        return $false
    }
    $usuario = "$env:USERDOMAIN\$env:USERNAME"
    $acao = New-ScheduledTaskAction -Execute $script:ExePrograma -Argument '-Vigiar'
    $gatilho = New-ScheduledTaskTrigger -AtLogOn -User $usuario
    $gatilho.Delay = 'PT15S'
    $quem = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Highest
    $config = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $NomeTarefa -Description $DescricaoTarefa -Action $acao -Trigger $gatilho -Principal $quem -Settings $config -Force | Out-Null
    if (Vigia-Ligado) { Registrar 'Início automático com o Windows ligado'; return $true }
    return $false
}

function Parar-Vigia {
    Processos-Do-Programa | Where-Object { $_.CommandLine -like '*-Vigiar*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
}

# Vigia que já estava ligado por uma versão antiga: a tarefa passa a usar o .exe e a ter uma descrição clara
function Corrigir-Inicio {
    if (-not (Vigia-Ligado)) { return }
    $tarefa = Join-Path $env:SystemRoot "System32\Tasks\$NomeTarefa"
    $xml = Get-Content -LiteralPath $tarefa -Raw
    if ($xml -notmatch 'Consertar Impressora\.exe' -or $xml -notmatch '<Description>') { Registrar-Inicio | Out-Null }
}

function Alternar-Vigia {
    if (Vigia-Ligado) {
        if (-not (Perguntar ("Deseja desligar o vigia?`n`nO programa deixará de iniciar com o Windows e não cuidará mais " +
                "da impressora sozinho."))) { return }
        Titulo 'Desligando o vigia'
        Stop-ScheduledTask -TaskName $NomeTarefa
        Unregister-ScheduledTask -TaskName $NomeTarefa -Confirm:$false
        Parar-Vigia
        Set-Content -Path $ArqVigiaDesligado -Value (Get-Date)
        Ok 'Vigia desligado. O programa não vai mais iniciar com o Windows.'
        return
    }
    Titulo 'Ligando o vigia em segundo plano'
    Remove-Item -Path $ArqVigiaDesligado -Force
    if (Registrar-Inicio) {
        Garantir-Vigia -Boasvindas
        Ok 'Vigia ligado.'
        Info 'Um ícone de impressora aparece perto do relógio do Windows'
        Info '(se não aparecer, clique na setinha ^ ao lado do relógio).'
        Info 'A cada dois minutos, ele confere as impressoras e conserta sozinho,'
        Info 'e já começa sozinho toda vez que você ligar o computador.'
    } else { Erro 'Não consegui ligar o vigia.' }
}


function Checar-Vigia {
    $eventos = @()
    if ((Get-Service Spooler).Status -ne 'Running') {
        Start-Service Spooler
        Start-Sleep -Seconds 3
        $eventos += 'O serviço de impressão havia parado e foi reativado.'
    }
    $temRede = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
    foreach ($p in Get-Impressoras) {
        $cim = Get-Cim $p.Name
        if ($cim.WorkOffline) {
            $cim | Set-CimInstance -Property @{ WorkOffline = $false }
            $eventos += "$($p.Name) estava em modo ""offline"" e foi reativada."
        }
        if (Esta-Pausada $p $cim) {
            Invoke-CimMethod -InputObject $cim -MethodName Resume | Out-Null
            $eventos += "$($p.Name) estava pausada, e a impressão foi retomada."
        }
        # Avisa uma vez só sobre papel, tinta, tampa...
        $fisico = Erro-Fisico $cim
        $chave = "fisico:$($p.Name)"
        if ($fisico -and $script:Avisadas[$chave] -ne $fisico) { $script:Avisadas[$chave] = $fisico; $eventos += "$($p.Name) $fisico" }
        if (-not $fisico) { $script:Avisadas.Remove($chave) }
        # Documento travado: avisa (não apaga sozinho o que a pessoa mandou imprimir)
        $chaveFila = "fila:$($p.Name)"
        if ((Documentos-Travados $p.Name).Count -gt 0) {
            if (-not $script:Avisadas.ContainsKey($chaveFila)) {
                $script:Avisadas[$chaveFila] = $true
                $eventos += "Há um documento travado na fila da $($p.Name). Clique no ícone e escolha ""Não está imprimindo""."
            }
        } else { $script:Avisadas.Remove($chaveFila) }
        $ip = IP-Da-Impressora $p
        if (-not $ip -or -not $temRede) { continue }
        # Driver universal na conexão direta: corrige uma vez (se não der, não insiste)
        $chaveDriver = "driver:$($p.Name)"
        if (-not $script:Avisadas.ContainsKey($chaveDriver)) {
            $corrigiu = Corrigir-Driver-Universal $p
            if ($corrigiu -eq $true) {
                $eventos += "$($p.Name) estava com uma conexão que fazia a impressão sair com símbolos estranhos. A conexão foi corrigida."
                $p = Get-Printer -Name $p.Name
                $ip = IP-Da-Impressora $p
                if (-not $ip) { continue }
            } elseif ($corrigiu -eq $false) { $script:Avisadas[$chaveDriver] = $true }
        }
        if (Responde $ip) {
            $script:Sumidas.Remove($p.Name)
            $script:Avisadas.Remove($p.Name)
            if (-not (Test-Path $ArqRede) -and (WiFi-Na-Rede-Da-Impressora @($ip))) { Lembrar-Rede }
            continue
        }
        $ultima = $script:Sumidas[$p.Name]
        if ($ultima -and ((Get-Date) - $ultima).TotalMinutes -lt 10) { continue }
        $script:Sumidas[$p.Name] = Get-Date
        $script:RedeCache = $null
        $script:Modelos = @{}
        $novo = Reencontrar $p
        if ($novo -and (Trocar-IP $p $novo)) {
            $script:Sumidas.Remove($p.Name)
            $eventos += "$($p.Name) mudou de endereço na rede e já foi reconectada."
        } elseif (-not $script:Avisadas.ContainsKey($p.Name)) {
            $script:Avisadas[$p.Name] = $true
            $eventos += "$($p.Name) não está respondendo. Verifique se ela está ligada e se o computador está na mesma rede Wi-Fi, mesmo usando cabo de rede."
        }
    }
    return $eventos
}

function Rodar-Checagem {
    $ev = @(Checar-Vigia)
    if ($ev.Count -gt 0) {
        foreach ($e in $ev) { Registrar "VIGIA: $e" }
        $script:Icone.ShowBalloonTip(6000, 'Impressora', ($ev -join "`n"), [System.Windows.Forms.ToolTipIcon]::Info)
    }
    $script:Icone.Text = 'Vigia da impressora - conferido às ' + (Get-Date -Format 'HH:mm')
}

function Reiniciar-Vigia-Atualizado($nova) {
    Iniciar-Programa '-Vigiar -Reiniciando'
    $script:Relogio.Stop()
    if ($script:RelogioAtualizacao) { $script:RelogioAtualizacao.Stop() }
    $script:Icone.Visible = $false
    $script:Icone.Dispose()
    try { $script:Trava.ReleaseMutex() } catch { }
    [System.Windows.Forms.Application]::Exit()
}

function Abrir-Janela-Separada {
    Iniciar-Programa
}

function Iniciar-Vigia {
    $script:Trava = New-Object System.Threading.Mutex($false, 'Global\ConsertarImpressoraVigia')
    $espera = 0; if ($Reiniciando) { $espera = 20000 }
    $peguei = $false
    try { $peguei = $script:Trava.WaitOne($espera) } catch [System.Threading.AbandonedMutexException] { $peguei = $true }
    if (-not $peguei) { Remove-Item -LiteralPath $ArqTentativa -Force -ErrorAction SilentlyContinue; exit }   # já tem um vigia: não é erro

    $script:Sumidas = @{}
    $script:Avisadas = @{}
    Corrigir-Inicio
    Registrar-Desinstalador

    $script:Icone = New-Object System.Windows.Forms.NotifyIcon
    $script:Icone.Icon = Icone-Do-Visual 16
    Marcar-Estavel
    Aplicar-Icones-Do-Sistema
    $script:Icone.Text = 'Vigia da impressora'
    $script:Icone.Visible = $true
    if ($Reiniciando) {
        $script:Icone.ShowBalloonTip(10000, "Atualizado para a versão $($script:Versao)",
            (($script:Novidades | ForEach-Object { "• $_" }) -join "`n"),
            [System.Windows.Forms.ToolTipIcon]::Info)
    } elseif (Test-Path $ArqVoltou) {
        $script:Icone.ShowBalloonTip(10000, 'Consertar Impressora', (Aviso-Voltou), [System.Windows.Forms.ToolTipIcon]::Info)
    } elseif ($Boasvindas) {
        $script:Icone.ShowBalloonTip(8000, 'Estou aqui!',
            "Continuo cuidando da impressora ao lado do relógio.`nClique duas vezes no ícone para abrir.",
            [System.Windows.Forms.ToolTipIcon]::Info)
    }

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $iAbrir    = $menu.Items.Add('Abrir Consertar Impressora')
    $iChecar   = $menu.Items.Add('Verificar agora')
    $iCompleto = $menu.Items.Add('Conserto completo (limpa a fila travada)')
    $iAtualizar = $menu.Items.Add('Procurar atualização do programa')
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $iSair     = $menu.Items.Add('Fechar o programa')
    $script:Icone.ContextMenuStrip = $menu

    $iAbrir.add_Click({ Abrir-Janela-Separada })
    $script:Icone.add_DoubleClick({ Abrir-Janela-Separada })
    $iChecar.add_Click({
        Rodar-Checagem
        $script:Icone.ShowBalloonTip(3000, 'Impressora', 'Verificação feita.', [System.Windows.Forms.ToolTipIcon]::Info)
    })
    $iCompleto.add_Click({
        Consertar
        $script:Icone.ShowBalloonTip(4000, 'Impressora', 'Conserto completo realizado. Envie a impressão novamente.', [System.Windows.Forms.ToolTipIcon]::Info)
    })
    $iAtualizar.add_Click({
        $nova = Procurar-Atualizacao
        if ($nova) { Reiniciar-Vigia-Atualizado $nova; return }
        if ($script:FalhaAtualizacao) { $msg = 'Não foi possível verificar agora. Verifique a internet e tente novamente.' }
        else { $msg = "Está tudo em dia. Você já está com a versão mais recente ($($script:Versao))." }
        $script:Icone.ShowBalloonTip(5000, 'Consertar Impressora', $msg, [System.Windows.Forms.ToolTipIcon]::Info)
    })
    $iSair.add_Click({
        # Janelinha invisível só para a pergunta aparecer na frente de tudo
        $dono = New-Object System.Windows.Forms.Form
        $dono.TopMost = $true; $dono.ShowInTaskbar = $false
        $dono.StartPosition = 'Manual'; $dono.Location = New-Object System.Drawing.Point(-2000, -2000)
        $dono.Size = New-Object System.Drawing.Size(1, 1)
        $dono.Show()
        $resposta = [System.Windows.Forms.MessageBox]::Show($dono,
            ("Tem certeza de que deseja fechar o Consertar Impressora?`n`n" +
             "Enquanto estiver fechado, a impressora não será acompanhada.`n" +
             "O programa voltará sozinho na próxima vez que você ligar o computador."),
            'Fechar o programa', 'YesNo', 'Question', 'Button2')
        $dono.Close(); $dono.Dispose()
        if ($resposta -ne 'Yes') { return }

        Registrar 'VIGIA: fechado pelo usuário'
        # Fecha também a janela principal, se estiver aberta
        Processos-Do-Programa | Where-Object { $_.CommandLine -notlike '*-Vigiar*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        $script:Relogio.Stop()
        $script:Icone.Visible = $false
        $script:Icone.Dispose()
        [System.Windows.Forms.Application]::Exit()
    })

    Registrar 'VIGIA: iniciado'
    if (Test-Path $ArqPrincipal) {
        $principal = (Get-Content $ArqPrincipal -Raw).Trim()
        if ($principal) { Definir-Padrao $principal | Out-Null }
    }
    Rodar-Checagem

    $script:Relogio = New-Object System.Windows.Forms.Timer
    $script:Relogio.Interval = 120000
    $script:Relogio.add_Tick({ Rodar-Checagem })
    $script:Relogio.Start()

    # Atualização: confere 30 segundos depois de ligar e depois a cada 30 minutos
    $script:RelogioAtualizacao = New-Object System.Windows.Forms.Timer
    $script:RelogioAtualizacao.Interval = 30000
    $script:RelogioAtualizacao.add_Tick({
        $script:RelogioAtualizacao.Interval = 1800000
        if (-not [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()) { return }
        $nova = Procurar-Atualizacao
        if (-not $nova -and (Versao-De-Arquivo $ArqInstalado) -gt [version]$script:Versao) { $nova = Versao-De-Arquivo $ArqInstalado }
        if ($nova) { Reiniciar-Vigia-Atualizado $nova }
    })
    $script:RelogioAtualizacao.Start()

    # Quando o visual muda na janela, o ícone perto do relógio muda junto
    $script:RelogioVisual = New-Object System.Windows.Forms.Timer
    $script:RelogioVisual.Interval = 3000
    $script:RelogioVisual.add_Tick({
        $v = 'fofo'
        if (Test-Path $ArqVisual) { $v = "$(Get-Content $ArqVisual -Raw -ErrorAction SilentlyContinue)".Trim() }
        if ($v -ne 'profissional') { $v = 'fofo' }
        if ($v -ne $script:Visual) {
            Aplicar-Visual $v
            try { $script:Icone.Icon = Icone-Do-Visual 16 } catch { }
            Aplicar-Icones-Do-Sistema
        }
    })
    $script:RelogioVisual.Start()

    [System.Windows.Forms.Application]::Run()
    exit
}

# ============================================================
#   DESENHOS FOFOS
# ============================================================
function Retangulo-Redondo($x, $y, $w, $h, $r) {
    $c = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $c.AddArc($x, $y, $d, $d, 180, 90)
    $c.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $c.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $c.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $c.CloseFigure()
    return $c
}

# Desenha a impressorinha. $humor: 'feliz', 'triste' ou 'pensando'. $e = escala
function Desenhar-Impressora($g, $humor, $e = 1.0) {
    $g.SmoothingMode = 'AntiAlias'
    $traco = New-Object System.Drawing.Pen((Cor 120 96 150), (2.2 * $e))
    $traco.LineJoin = 'Round'

    # folha saindo por cima
    $folha = Retangulo-Redondo (32 * $e) (6 * $e) (46 * $e) (34 * $e) (4 * $e)
    $g.FillPath((New-Object System.Drawing.SolidBrush($script:Cor.Branco)), $folha)
    $g.DrawPath($traco, $folha)
    $linha = New-Object System.Drawing.Pen((Cor 246 180 205), (2 * $e))
    $g.DrawLine($linha, (40 * $e), (16 * $e), (70 * $e), (16 * $e))
    $g.DrawLine($linha, (40 * $e), (24 * $e), (62 * $e), (24 * $e))

    # corpo
    $corpo = Retangulo-Redondo (10 * $e) (30 * $e) (90 * $e) (52 * $e) (14 * $e)
    $g.FillPath((New-Object System.Drawing.SolidBrush((Cor 214 198 246))), $corpo)
    $g.DrawPath($traco, $corpo)

    # bandeja
    $bandeja = Retangulo-Redondo (24 * $e) (74 * $e) (62 * $e) (16 * $e) (5 * $e)
    $g.FillPath((New-Object System.Drawing.SolidBrush($script:Cor.Branco)), $bandeja)
    $g.DrawPath($traco, $bandeja)

    # botãozinho
    $g.FillEllipse((New-Object System.Drawing.SolidBrush((Cor 157 226 196))), (84 * $e), (38 * $e), (8 * $e), (8 * $e))

    # bochechas
    $rosa = New-Object System.Drawing.SolidBrush((Cor 249 176 204))
    $g.FillEllipse($rosa, (25 * $e), (56 * $e), (11 * $e), (7 * $e))
    $g.FillEllipse($rosa, (74 * $e), (56 * $e), (11 * $e), (7 * $e))

    # olhos
    $olho = New-Object System.Drawing.SolidBrush((Cor 74 59 82))
    if ($humor -eq 'feliz') {
        $g.FillEllipse($olho, (36 * $e), (45 * $e), (8 * $e), (9 * $e))
        $g.FillEllipse($olho, (66 * $e), (45 * $e), (8 * $e), (9 * $e))
        $brilho = New-Object System.Drawing.SolidBrush($script:Cor.Branco)
        $g.FillEllipse($brilho, (38 * $e), (46.5 * $e), (3 * $e), (3 * $e))
        $g.FillEllipse($brilho, (68 * $e), (46.5 * $e), (3 * $e), (3 * $e))
    } else {
        $g.FillEllipse($olho, (37 * $e), (47 * $e), (7 * $e), (7 * $e))
        $g.FillEllipse($olho, (66 * $e), (47 * $e), (7 * $e), (7 * $e))
    }

    # boca
    $boca = New-Object System.Drawing.Pen((Cor 74 59 82), (2.2 * $e))
    $boca.StartCap = 'Round'; $boca.EndCap = 'Round'
    if ($humor -eq 'feliz')      { $g.DrawArc($boca, (47 * $e), (52 * $e), (16 * $e), (10 * $e), 10, 160) }
    elseif ($humor -eq 'triste') {
        $g.DrawArc($boca, (47 * $e), (60 * $e), (16 * $e), (9 * $e), 190, 160)
        $gota = New-Object System.Drawing.SolidBrush((Cor 150 200 240))
        $g.FillEllipse($gota, (86 * $e), (50 * $e), (7 * $e), (10 * $e))
    } else { $g.DrawLine($boca, (49 * $e), (61 * $e), (61 * $e), (61 * $e)) }
}

function Icone-Fofo {
    foreach ($arq in @((Join-Path (Split-Path $script:Caminho) 'icone.ico'), (Join-Path $PastaConfig 'icone.ico'))) {
        if (Test-Path $arq) { try { return New-Object System.Drawing.Icon($arq, 32, 32) } catch { } }
    }
    try {
        $bmp = New-Object System.Drawing.Bitmap(64, 64)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.TranslateTransform(4, 6)
        Desenhar-Impressora $g 'feliz' 0.52
        $g.Dispose()
        return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    } catch {
        return [System.Drawing.SystemIcons]::Application
    }
}

# Ícone do visual profissional: gerado pelo próprio programa (vários tamanhos, nítido em todo lugar)
$ArqIconePro = Join-Path $PastaConfig 'icone-profissional.ico'
function Criar-Icone-Profissional {
    $tamanhos = @(16, 20, 24, 32, 40, 48, 64, 256)
    $imagens = @()
    foreach ($t in $tamanhos) {
        $bmp = New-Object System.Drawing.Bitmap($t, $t, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.ScaleTransform(($t / 86.0), ($t / 86.0))
        $g.TranslateTransform(-14, -10)
        Desenhar-Marca $g
        $g.Dispose()
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $imagens += , $ms.ToArray()
    }
    $saida = New-Object System.IO.MemoryStream
    $w = New-Object System.IO.BinaryWriter($saida)
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$tamanhos.Count)
    $posicao = 6 + 16 * $tamanhos.Count
    for ($n = 0; $n -lt $tamanhos.Count; $n++) {
        $lado = $tamanhos[$n] % 256
        $w.Write([byte]$lado); $w.Write([byte]$lado); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32)
        $w.Write([uint32]$imagens[$n].Length); $w.Write([uint32]$posicao)
        $posicao += $imagens[$n].Length
    }
    foreach ($img in $imagens) { $w.Write($img) }
    $w.Flush()
    [IO.File]::WriteAllBytes($ArqIconePro, $saida.ToArray())
    $w.Dispose()
}

function Icone-Do-Visual($tamanho = 32) {
    if (Visual-Profissional) {
        try {
            if (-not (Test-Path $ArqIconePro)) { Criar-Icone-Profissional }
            return New-Object System.Drawing.Icon($ArqIconePro, $tamanho, $tamanho)
        } catch { }
    }
    return Icone-Fofo
}

# Ícone na lista de aplicativos do Windows, conforme o visual
function Aplicar-Icones-Do-Sistema {
    $icone = Join-Path $PastaConfig 'icone.ico'
    $exibir = "$($script:ExePrograma),0"
    if ((Visual-Profissional) -and (Test-Path $ArqIconePro)) { $icone = $ArqIconePro; $exibir = $ArqIconePro }
    try { if (Test-Path $ChaveDesinstalar) { Set-ItemProperty -Path $ChaveDesinstalar -Name 'DisplayIcon' -Value $exibir } } catch { }
}

# ============================================================
#   ATUALIZAR AGORA (pelo botão)
# ============================================================
function Atualizar-Agora {
    Titulo 'Procurando versão nova do programa...'
    $nova = Procurar-Atualizacao
    if (-not $nova) {
        $instalada = Versao-De-Arquivo $ArqInstalado
        if ($instalada -gt [version]$script:Versao) { $nova = $instalada }
        else {
            if ($script:FalhaAtualizacao) {
                Erro 'Não foi possível verificar agora.'
                Avisar "Não foi possível verificar se há uma versão nova.`n`nVerifique a conexão com a internet e tente novamente em alguns minutos."
            } else {
                Ok "Você já está com a versão mais recente ($($script:Versao))."
                Avisar "Está tudo em dia.`n`nVocê já está com a versão mais recente do programa ($($script:Versao))."
            }
            return
        }
    }
    Ok "Versão $nova instalada."
    Avisar "O programa foi atualizado para a versão $nova.`n`nA janela será reaberta."
    Parar-Vigia
    Start-Sleep -Seconds 1
    if (Vigia-Ligado) { Garantir-Vigia }
    try { $script:TravaJanela.ReleaseMutex() } catch { }
    Iniciar-Programa
    $script:Fechando = $true
    $script:Form.Close()
}

# ============================================================
#   NOVIDADES (uma vez por versão, só para quem atualizou)
# ============================================================
function Mostrar-Novidades {
    $arq = Join-Path $PastaConfig 'novidades-vistas.txt'
    $vista = [version]'0.0.0'
    if (Test-Path $arq) { try { $vista = [version]((Get-Content $arq -Raw).Trim()) } catch { } }
    if ($vista -ge [version]$script:Versao) { return }
    Set-Content -Path $arq -Value $script:Versao
    $lista = ($script:Novidades | ForEach-Object { "•  $_" }) -join "`n"
    Avisar "O programa foi atualizado para a versão $($script:Versao).`n`nO que mudou:`n$lista"
}

# ============================================================
#   JANELA DE TEXTO (diagnóstico, últimos consertos, guias)
# ============================================================
function Mostrar-Texto($titulo, $texto, [switch]$Copiar, $rotuloLink = $null, $link = $null) {
    if (-not $script:Form) { return }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Consertar Impressora'
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.BackColor = $script:Cor.Fundo
    $f.Font = Fonte $script:Tam.Corpo
    $f.Icon = $script:Form.Icon

    $l = New-Object System.Windows.Forms.Label
    $l.Text = $titulo; $l.AutoSize = $false
    $l.Font = Fonte $script:Tam.Secao -Negrito
    $l.ForeColor = $script:Cor.Texto
    $alt = Altura-Texto $titulo $l.Font 600
    $l.Location = New-Object System.Drawing.Point(18, 14); $l.Size = New-Object System.Drawing.Size(600, $alt)
    $f.Controls.Add($l)

    $caixa = New-Object System.Windows.Forms.TextBox
    $caixa.Multiline = $true; $caixa.ReadOnly = $true; $caixa.ScrollBars = 'Vertical'; $caixa.WordWrap = $true
    $caixa.BackColor = $script:Cor.Branco; $caixa.ForeColor = $script:Cor.Texto
    $caixa.BorderStyle = 'FixedSingle'
    $caixa.Font = Fonte $script:Tam.Corpo
    $caixa.Text = ("$texto" -replace "`r?`n", "`r`n")
    $yCaixa = 14 + $alt + 10
    $caixa.Location = New-Object System.Drawing.Point(18, $yCaixa); $caixa.Size = New-Object System.Drawing.Size(600, 330)
    $f.Controls.Add($caixa)

    $yBotoes = $yCaixa + 330 + 14
    $x = 18
    if ($Copiar) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = 'Copiar'; $b.Tag = $caixa
        $b.Location = New-Object System.Drawing.Point($x, $yBotoes); $b.Size = New-Object System.Drawing.Size(130, 40)
        $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.BackColor = $script:Cor.Menta; $b.ForeColor = $script:Cor.Texto
        $b.Font = Fonte $script:Tam.Corpo -Negrito
        $b.add_Click({
            try { [System.Windows.Forms.Clipboard]::SetText($this.Tag.Text); $this.Text = 'Copiado ✓' } catch { $this.Text = 'Não copiou' }
        })
        $f.Controls.Add($b)
        $x += 142
    }
    if ($rotuloLink -and $link) {
        $b2 = New-Object System.Windows.Forms.Button
        $b2.Text = $rotuloLink; $b2.Tag = $link
        $b2.Location = New-Object System.Drawing.Point($x, $yBotoes); $b2.Size = New-Object System.Drawing.Size(250, 40)
        $b2.FlatStyle = 'Flat'; $b2.FlatAppearance.BorderSize = 0; $b2.BackColor = $script:Cor.Ceu; $b2.ForeColor = $script:Cor.Texto
        $b2.add_Click({ Start-Process "$($this.Tag)" })
        $f.Controls.Add($b2)
    }
    $fechar = New-Object System.Windows.Forms.Button
    $fechar.Text = 'Fechar'; $fechar.DialogResult = 'Cancel'
    $fechar.Location = New-Object System.Drawing.Point(498, $yBotoes); $fechar.Size = New-Object System.Drawing.Size(120, 40)
    $fechar.FlatStyle = 'Flat'; $fechar.FlatAppearance.BorderSize = 0; $fechar.BackColor = $script:Cor.Cinza; $fechar.ForeColor = $script:Cor.Texto
    $f.Controls.Add($fechar)
    $f.CancelButton = $fechar
    $f.ClientSize = New-Object System.Drawing.Size(636, ($yBotoes + 56))
    $f.add_Shown({ param($s, $e) $s.ActiveControl = $null })
    [void]$f.ShowDialog($script:Form)
    $f.Dispose()
}

# ============================================================
#   COPIAR DIAGNÓSTICO
# ============================================================
function Gerar-Diagnostico {
    $l = New-Object System.Collections.Generic.List[string]
    $l.Add('CONSERTAR IMPRESSORA - DIAGNÓSTICO')
    $l.Add("Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
    $l.Add("Versão do programa: $($script:Versao)")
    $os = Get-CimInstance Win32_OperatingSystem
    $l.Add("Windows: $($os.Caption) (versão $($os.Version))")
    $l.Add("Computador: $env:COMPUTERNAME")
    $vigia = 'não'; if (Vigia-Ligado) { $vigia = 'sim' }
    $l.Add("Vigia ligado: $vigia")
    $r = Situacao-Rede
    $cabo = 'não'; if ($r.Cabo) { $cabo = 'sim' }
    $wifi = 'desligado'; if ($r.WifiLigado) { $wifi = "ligado ($($r.NomeWifi))" }
    $l.Add("Rede: cabo = $cabo; Wi-Fi = $wifi")
    $l.Add("Endereços do computador: $((Meus-IPs) -join ', ')")
    $alvoWifi = '(ainda não sei)'; if (Test-Path $ArqRede) { $alvoWifi = (Get-Content $ArqRede -Raw -Encoding UTF8).Trim() }
    $l.Add("Wi-Fi da impressora: $alvoWifi")
    $l.Add("Placas de Wi-Fi: $((@(Placas-WiFi) | ForEach-Object { "$($_.Name) [$($_.Status)]" }) -join '; ')")
    $l.Add("Redes salvas: $((@(Redes-Salvas)) -join ', ')")
    $vis = @(Redes-Visiveis)
    $l.Add("Redes ao alcance: $($vis -join ', ')$(if ($script:WiFiSemLocalizacao) { ' (Windows bloqueando: Localização desligada)' })")
    $padrao = (Padrao-Qualquer-Cim).Name
    $l.Add("Impressora padrão: $padrao")
    $l.Add('')
    $l.Add('IMPRESSORAS')
    $lista = Get-Impressoras
    if ($lista.Count -eq 0) { $l.Add('(nenhuma instalada)') }
    foreach ($p in $lista) {
        Respirar
        $ip = IP-Da-Impressora $p
        $rede = '-'
        if ($ip) { if (Responde $ip) { $rede = 'responde' } else { $rede = 'NÃO responde' } }
        $l.Add("- $($p.Name)")
        $l.Add("    driver: $($p.DriverName)")
        $l.Add("    conexão: $(Tipo-Conexao $p) | porta: $($p.PortName) | rede: $rede")
        $l.Add("    situação: $($p.PrinterStatus) | documentos na fila: $($p.JobCount)")
    }
    $l.Add('')
    $l.Add('ÚLTIMAS ANOTAÇÕES DO HISTÓRICO')
    if (Test-Path $ArqHistorico) { foreach ($x in @(Get-Content $ArqHistorico -Tail 40)) { $l.Add($x) } }
    return ($l -join "`r`n")
}

function Copiar-Diagnostico {
    Titulo 'Preparando o diagnóstico...'
    $texto = Gerar-Diagnostico
    $copiou = $false
    try { [System.Windows.Forms.Clipboard]::SetText($texto); $copiou = $true } catch { }
    if ($copiou) { Ok 'Diagnóstico copiado. Cole onde precisar com Ctrl+V.' }
    Mostrar-Texto ("Diagnóstico" + $(if ($copiou) { ' (já copiado: cole com Ctrl+V)' } else { '' })) $texto -Copiar
}

# ============================================================
#   FILA DE IMPRESSÃO
# ============================================================
function Status-Simples($s) {
    $t = "$s"
    if ($t -match 'Error|Erro') { return 'com erro' }
    if ($t -match 'Printing|Imprimindo') { return 'imprimindo' }
    if ($t -match 'Paused|Pausad') { return 'pausado' }
    if ($t -match 'Deleting') { return 'sendo cancelado' }
    if ($t -match 'Offline') { return 'impressora desconectada' }
    if ($t -match 'Blocked') { return 'bloqueado' }
    return 'aguardando'
}

function Ver-Fila($soDe = $null) {
    Titulo 'Fila de impressão'
    $docs = @()
    foreach ($p in Get-Impressoras) {
        if ($soDe -and $p.Name -ne $soDe) { continue }
        foreach ($j in @(Fila-De $p.Name)) { $docs += [pscustomobject]@{ Impressora = $p.Name; Doc = $j } }
    }
    if ($docs.Count -eq 0) {
        Ok 'A fila está vazia.'
        Avisar 'Não há nenhum documento esperando para imprimir.'
        return
    }
    $textos = foreach ($x in $docs) {
        $hora = ''
        if ($x.Doc.SubmittedTime) { $hora = "  ·  enviado às $($x.Doc.SubmittedTime.ToString('HH:mm'))" }
        "$($x.Doc.DocumentName)  ·  $($x.Impressora)  ·  $(Status-Simples $x.Doc.JobStatus)$hora"
    }
    $opcoes = @($textos)
    if ($docs.Count -gt 1) { $opcoes = @(">>  Cancelar todos os documentos ($($docs.Count))") + $textos }
    $i = Escolher 'Documentos esperando para imprimir. Qual você deseja cancelar?' $opcoes 'Cancelar documento' 'Voltar'
    if ($i -lt 0) { return }
    if ($docs.Count -gt 1 -and $i -eq 0) {
        if (-not (Perguntar "Deseja cancelar todos os $($docs.Count) documentos da fila?" -PadraoNao)) { return }
        $alvos = $docs
    } else {
        if ($docs.Count -gt 1) { $i-- }
        $alvos = @($docs[$i])
        if (-not (Perguntar "Deseja cancelar o documento ""$($alvos[0].Doc.DocumentName)""?" -PadraoNao)) { return }
    }
    Apagar-Documentos @($alvos | ForEach-Object { $_.Doc })
    Ok "$($alvos.Count) documento(s) cancelado(s)."
}

# ============================================================
#   ÚLTIMOS CONSERTOS
# ============================================================
function Ultimos-Consertos {
    if (-not (Test-Path $ArqHistorico)) { Avisar 'Ainda não há nada registrado.'; return }
    $linhas = @(Get-Content $ArqHistorico -Tail 600 | Where-Object {
        $_ -match '\s(OK|AVISO|ERRO|VIGIA): |Atualizado para|removid|Atalho removido|mudou para o IP' -and
        $_ -notmatch 'VIGIA: iniciado|Conserto (iniciado|terminado)' } | Select-Object -Last 30)
    if ($linhas.Count -eq 0) { Avisar 'Ainda não há nenhum conserto registrado.'; return }
    [array]::Reverse($linhas)
    $texto = ($linhas | ForEach-Object {
        $t = $_ -replace '^(\d\d/\d\d)/\d{4}\s+', '$1 '
        $t = $t -replace '\sOK: ', '  ✓ ' -replace '\sAVISO: ', '  ! ' -replace '\sERRO: ', '  ✗ ' -replace '\sVIGIA: ', '  (vigia) '
        $t
    }) -join "`r`n"
    Mostrar-Texto 'Últimos consertos (do mais recente para o mais antigo)' $texto
}

# ============================================================
#   GUIA: FIXAR O ENDEREÇO NO ROTEADOR
# ============================================================
function Guia-IP-Fixo {
    $lista = @(Get-Impressoras | Where-Object { IP-Da-Impressora $_ })
    if ($lista.Count -eq 0) {
        Avisar 'Nenhuma impressora está ligada pelo endereço (IP). Use primeiro "Mais opções" > "Ligar pelo endereço (IP)".'
        return
    }
    $p = $lista[0]
    if ($lista.Count -gt 1) {
        $i = Escolher 'Para qual impressora você deseja fixar o endereço?' ($lista | ForEach-Object { $_.Name })
        if ($i -lt 0) { return }
        $p = $lista[$i]
    }
    $ip = IP-Da-Impressora $p
    $mac = Get-MAC $ip
    if (-not $mac) { $mac = MAC-Salvo $p.Name }
    if (-not $mac) { $mac = '(não foi possível ler; a impressora precisa estar ligada)' }
    $roteador = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Ignore | Sort-Object RouteMetric | Select-Object -First 1).NextHop
    $texto = "Quando o roteador troca o endereço da impressora, ela some do computador. Para isso não acontecer, " +
        "peça ao roteador para reservar sempre o mesmo endereço para ela.`r`n`r`n" +
        "DADOS DA IMPRESSORA ""$($p.Name)""`r`n" +
        "•  Endereço (IP): $ip`r`n" +
        "•  Endereço físico (MAC): $mac`r`n`r`n" +
        "PASSO A PASSO`r`n" +
        "1. Clique em ""Abrir a página do roteador""" + $(if ($roteador) { " (endereço $roteador)" } else { '' }) + ".`r`n" +
        "2. Entre com o usuário e a senha do roteador. Normalmente, eles estão numa etiqueta embaixo do aparelho.`r`n" +
        "3. Procure uma opção chamada ""DHCP"", ""Reserva de endereço"", ""Endereço reservado"" ou ""IP fixo"".`r`n" +
        "4. Adicione uma reserva com o endereço físico (MAC) e o endereço (IP) acima.`r`n" +
        "5. Salve as alterações.`r`n`r`n" +
        "Se preferir, mostre estes dados a quem cuida da internet do local. O botão ""Copiar"" copia tudo."
    $link = $null; if ($roteador) { $link = "http://$roteador" }
    Mostrar-Texto 'Fixar o endereço da impressora no roteador' $texto -Copiar 'Abrir a página do roteador' $link
}

# ============================================================
#   REMOVER IMPRESSORA
# ============================================================
# Troca o nome com que a impressora aparece no computador (por exemplo, "Impressora da recepção")
function Renomear-Impressora {
    $p = Escolher-Impressora 'Qual impressora você deseja renomear?'
    if (-not $p) { return }
    $antigo = $p.Name
    $novo = "$(Pedir-Texto "Digite o novo nome para ""$antigo"":`n`n(por exemplo, Impressora da recepção)" $antigo)".Trim()
    if (-not $novo -or $novo -eq $antigo) { return }
    if ($novo -match '[\\,!]') { Avisar 'O nome não pode ter barra invertida (\), vírgula ou ponto de exclamação. Tente outro nome.'; return }
    if ($novo.Length -gt 200) { Avisar 'Esse nome está muito comprido. Use um nome mais curto.'; return }
    if ((Get-Printer -Name $novo -ErrorAction SilentlyContinue) -and $novo -ne $antigo) {
        Avisar "Já existe uma impressora chamada ""$novo"". Escolha outro nome."; return
    }

    Titulo "Renomeando ""$antigo"""
    $ok = Em-Segundo-Plano {
        param($antigo, $novo)
        Rename-Printer -Name $antigo -NewName $novo -ErrorAction SilentlyContinue
        [bool](Get-Printer -Name $novo -ErrorAction SilentlyContinue)
    } @($antigo, $novo)
    if (-not [bool]($ok | Select-Object -Last 1)) {
        Erro "Não foi possível renomear ""$antigo""."
        Avisar "Não consegui renomear ""$antigo"". Se ela estiver imprimindo, espere terminar e tente de novo."
        return
    }

    # As anotações do programa passam a usar o nome novo
    if ((Test-Path $ArqPrincipal) -and (Get-Content $ArqPrincipal -Raw).Trim() -eq $antigo) { Set-Content -Path $ArqPrincipal -Value $novo }
    if (Test-Path $ArqEnderecos) {
        $linhas = @(Get-Content $ArqEnderecos -Encoding UTF8 | Where-Object { $_ } | ForEach-Object {
            $partes = $_ -split "`t"
            if ($partes[0] -eq $antigo) { $partes[0] = $novo; $partes -join "`t" } else { $_ }
        })
        Set-Content -Path $ArqEnderecos -Value $linhas -Encoding UTF8
    }
    Ok """$antigo"" agora se chama ""$novo""."
}

# "Remover uma impressora": abre a tela de impressoras do Windows
function Remover-Pela-Tela-Windows {
    Titulo 'Remover impressora pela tela do Windows'
    Start-Process 'ms-settings:printers'
    Info 'Abri a tela de impressoras do Windows.'
    Info '1. Clique na impressora que você deseja remover.'
    Info '2. Clique em "Remover" e confirme.'
    Info 'A impressora não é afetada, e você pode instalá-la novamente quando quiser em "Instalar impressora".'
    Registrar 'Tela de impressoras do Windows aberta para remover uma impressora.'
}

function Remover-Impressora {
    $lista = Get-Impressoras
    if ($lista.Count -eq 0) { Avisar 'Não há nenhuma impressora instalada para remover.'; return }
    $nomes = @($lista | ForEach-Object { $_.Name })
    $opcoes = @($nomes)
    if ($nomes.Count -gt 1) { $opcoes = @(">>  Todas as impressoras ($($nomes.Count)) de uma vez") + $nomes }
    $i = Escolher 'Qual impressora você deseja remover deste computador?' $opcoes 'Remover'
    if ($i -lt 0) { return }

    if ($nomes.Count -gt 1 -and $i -eq 0) {
        $alvos = $nomes
        $lista = ($nomes | ForEach-Object { "•  $_" }) -join "`n"
        $pergunta = "Tem certeza de que deseja remover todas as impressoras deste computador?`n`n$lista`n`n" +
            "Elas serão retiradas da lista de impressoras, e os documentos que aguardam na fila serão cancelados.`n`n" +
            "As impressoras não são afetadas, e você pode instalá-las novamente em ""Instalar impressora""."
    } else {
        if ($nomes.Count -gt 1) { $i-- }
        $alvos = @($nomes[$i])
        $pergunta = "Tem certeza de que deseja remover ""$($alvos[0])"" deste computador?`n`n" +
            "Ela será retirada da lista de impressoras, e os documentos que aguardam na fila serão cancelados.`n`n" +
            "A impressora não é afetada, e você pode instalá-la novamente quando quiser em ""Instalar impressora""."
    }
    if (-not (Perguntar $pergunta -PadraoNao)) { return }

    $removidas = @(); $falharam = @()
    $n = 0
    foreach ($nome in $alvos) {
        $n++
        if ($alvos.Count -gt 1) { Titulo "Removendo $n de $($alvos.Count): $nome" } else { Titulo "Removendo ""$nome""" }
        # O trabalho pesado vai para segundo plano: a janela não trava
        $ok = Em-Segundo-Plano {
            param($nome)
            Get-PrintJob -PrinterName $nome -ErrorAction SilentlyContinue | Remove-PrintJob -ErrorAction SilentlyContinue
            Remove-Printer -Name $nome -ErrorAction SilentlyContinue
            -not (Get-Printer -Name $nome -ErrorAction SilentlyContinue)
        } @($nome)
        if ([bool]($ok | Select-Object -Last 1)) { Ok """$nome"" removida."; $removidas += $nome }
        else { $falharam += $nome }
    }

    # Alguma ficou presa? Reinicia o serviço de impressão e tenta de novo
    if ($falharam.Count -gt 0) {
        Info 'Algumas estavam ocupadas. Reiniciando o serviço de impressão e tentando novamente...'
        $resultado = Em-Segundo-Plano {
            param($nomes)
            Stop-Service -Name Spooler -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            Start-Service -Name Spooler -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 3
            foreach ($nome in $nomes) {
                Remove-Printer -Name $nome -ErrorAction SilentlyContinue
                if (-not (Get-Printer -Name $nome -ErrorAction SilentlyContinue)) { $nome }
            }
        } @(, $falharam)
        foreach ($nome in @($resultado)) { if ($nome) { Ok """$nome"" removida."; $removidas += $nome; $falharam = @($falharam | Where-Object { $_ -ne $nome }) } }
    }
    foreach ($nome in $falharam) { Erro "Não foi possível remover ""$nome""." }

    # Limpa o que ficou para trás: conexões por IP sem uso e anotações do programa
    if ($removidas.Count -gt 0) {
        Em-Segundo-Plano {
            $emUso = @(Get-Printer -ErrorAction SilentlyContinue | ForEach-Object { $_.PortName })
            Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'IP_*' -and $emUso -notcontains $_.Name } |
                ForEach-Object { Remove-PrinterPort -Name $_.Name -ErrorAction SilentlyContinue }
        } | Out-Null
        if ((Test-Path $ArqPrincipal) -and ($removidas -contains (Get-Content $ArqPrincipal -Raw).Trim())) { Remove-Item $ArqPrincipal -Force }
        if (Test-Path $ArqEnderecos) {
            $linhas = @(Get-Content $ArqEnderecos -Encoding UTF8 | Where-Object { $_ -and $removidas -notcontains ($_ -split "`t")[0] })
            Set-Content -Path $ArqEnderecos -Value $linhas -Encoding UTF8
        }
    }

    if ($falharam.Count -eq 0) {
        if ($removidas.Count -gt 1) { Avisar "Pronto. As $($removidas.Count) impressoras foram removidas deste computador." }
        else { Avisar "Pronto. ""$($removidas[0])"" foi removida deste computador." }
    } else {
        Avisar ("Não foi possível remover: $($falharam -join ', ').`n`nReinicie o computador e tente novamente.")
    }
}

# ============================================================
#   DESINSTALAR
#   Aparece em Configurações > Aplicativos do Windows e em Mais opções.
#   As impressoras continuam instaladas (são do Windows, não do programa).
# ============================================================
$ChaveDesinstalar = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\ConsertarImpressora'

# Registra o programa na lista de aplicativos instalados do Windows
function Registrar-Desinstalador {
    try {
        if (-not (Test-Path -LiteralPath $script:ExePrograma)) { return }
        if (-not (Test-Path $ChaveDesinstalar)) { New-Item -Path $ChaveDesinstalar -Force | Out-Null }
        $tamanhoKB = [int]((Get-ChildItem -LiteralPath $PastaConfig -File -Recurse -ErrorAction Ignore | Measure-Object Length -Sum).Sum / 1KB)
        $valores = @{
            DisplayName     = 'Consertar Impressora'
            DisplayVersion  = $script:Versao
            Publisher       = 'Consertar Impressora'
            DisplayIcon     = "$($script:ExePrograma),0"
            UninstallString = """$($script:ExePrograma)"" -Desinstalar"
            InstallLocation = $PastaConfig
            Comments        = 'Conserta, instala e cuida das impressoras.'
        }
        foreach ($k in $valores.Keys) { Set-ItemProperty -Path $ChaveDesinstalar -Name $k -Value $valores[$k] }
        Set-ItemProperty -Path $ChaveDesinstalar -Name 'EstimatedSize' -Value $tamanhoKB -Type DWord
        Set-ItemProperty -Path $ChaveDesinstalar -Name 'NoModify' -Value 1 -Type DWord
        Set-ItemProperty -Path $ChaveDesinstalar -Name 'NoRepair' -Value 1 -Type DWord
    } catch { }
}

# Janelinha de confirmação (funciona com ou sem a janela principal aberta)
function Confirmar-Desinstalacao {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Desinstalar o Consertar Impressora'
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.TopMost = $true
    $f.BackColor = $script:Cor.Fundo
    $f.Font = Fonte $script:Tam.Corpo
    $f.Icon = Icone-Do-Visual

    $titulo = 'Deseja desinstalar o Consertar Impressora?'
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $titulo; $l.AutoSize = $false
    $l.Font = Fonte $script:Tam.Secao -Negrito; $l.ForeColor = $script:Cor.Texto
    $altT = Altura-Texto $titulo $l.Font 460
    $l.Location = New-Object System.Drawing.Point(20, 16); $l.Size = New-Object System.Drawing.Size(460, $altT)
    $f.Controls.Add($l)

    $texto = "O programa vai parar de cuidar da impressora, deixará de iniciar com o Windows e será apagado deste computador.`n`n" +
        "As suas impressoras continuam instaladas e funcionando normalmente."
    $d = New-Object System.Windows.Forms.Label
    $d.Text = $texto; $d.AutoSize = $false; $d.ForeColor = $script:Cor.Texto
    $altD = Altura-Texto $texto $d.Font 460
    $d.Location = New-Object System.Drawing.Point(20, ($l.Bottom + 8)); $d.Size = New-Object System.Drawing.Size(460, $altD)
    $f.Controls.Add($d)

    $caixa = New-Object System.Windows.Forms.CheckBox
    $caixa.Text = 'Remover também todas as impressoras deste computador'
    $caixa.Checked = $false
    $caixa.AutoSize = $true
    $caixa.ForeColor = $script:Cor.Suave
    $caixa.Location = New-Object System.Drawing.Point(22, ($d.Bottom + 10))
    $f.Controls.Add($caixa)

    $yB = $d.Bottom + 52
    $sim = New-Object System.Windows.Forms.Button
    $sim.Text = 'Desinstalar'; $sim.DialogResult = 'OK'
    $sim.Location = New-Object System.Drawing.Point(230, $yB); $sim.Size = New-Object System.Drawing.Size(130, 40)
    $sim.FlatStyle = 'Flat'; $sim.FlatAppearance.BorderSize = 0; $sim.BackColor = $script:Cor.Rosa; $sim.ForeColor = $script:Cor.Texto
    $f.Controls.Add($sim)
    $nao = New-Object System.Windows.Forms.Button
    $nao.Text = 'Cancelar'; $nao.DialogResult = 'Cancel'
    $nao.Location = New-Object System.Drawing.Point(370, $yB); $nao.Size = New-Object System.Drawing.Size(110, 40)
    $nao.FlatStyle = 'Flat'; $nao.FlatAppearance.BorderSize = 0; $nao.BackColor = $script:Cor.Menta; $nao.ForeColor = $script:Cor.Texto
    $nao.Font = Fonte $script:Tam.Corpo -Negrito
    $f.Controls.Add($nao)
    $f.AcceptButton = $nao; $f.CancelButton = $nao      # Enter = Cancelar (ninguém desinstala sem querer)
    $f.ActiveControl = $nao
    $f.ClientSize = New-Object System.Drawing.Size(500, ($yB + 56))

    $r = $f.ShowDialog()
    $tirarImpressoras = $caixa.Checked
    $f.Dispose()
    if ($r -ne 'OK') { return $null }
    return [pscustomobject]@{ RemoverImpressoras = $tirarImpressoras }
}

function Desinstalar-Programa {
    $escolha = Confirmar-Desinstalacao
    if (-not $escolha) { return $false }
    Registrar 'DESINSTALAÇÃO pedida pela pessoa'
    if ($script:Log) { Titulo 'Desinstalando o Consertar Impressora...' }

    # 1) Fecha o vigia e qualquer outra janela do programa
    Processos-Do-Programa | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    # 2) Tira o início automático com o Windows
    try { Unregister-ScheduledTask -TaskName $NomeTarefa -Confirm:$false -ErrorAction Stop } catch { }
    # 3) Impressoras (só se a pessoa marcou)
    if ($escolha.RemoverImpressoras) {
        foreach ($p in Get-Impressoras) {
            Get-PrintJob -PrinterName $p.Name -ErrorAction Ignore | Remove-PrintJob -ErrorAction SilentlyContinue
            Remove-Printer -Name $p.Name -ErrorAction SilentlyContinue
        }
        Get-PrinterPort -ErrorAction Ignore | Where-Object { $_.Name -like 'IP_*' } | ForEach-Object { Remove-PrinterPort -Name $_.Name -ErrorAction SilentlyContinue }
    }
    # 4) Registros do programa no Windows e atalhos/cópias antigas
    Remove-Item -Path $ChaveDesinstalar -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path 'HKCU:\Software\Classes\AppUserModelId\ConsertarImpressora' -Recurse -Force -ErrorAction SilentlyContinue
    Remover-Atalhos-Antigos
    Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'ConsertarImpressora') -Recurse -Force -ErrorAction SilentlyContinue

    $msg = "O Consertar Impressora foi desinstalado.`n`n"
    if ($escolha.RemoverImpressoras) { $msg += 'As impressoras também foram removidas.' }
    else { $msg += 'As suas impressoras continuam funcionando normalmente.' }
    [void][System.Windows.Forms.MessageBox]::Show($msg, 'Consertar Impressora', 'OK', 'Information')

    # 5) A pasta do programa é apagada alguns segundos depois de ele fechar
    #    (um programa não consegue apagar a si mesmo enquanto está aberto)
    Start-Process cmd.exe -WindowStyle Hidden -ArgumentList "/c timeout /t 5 /nobreak >nul & rmdir /s /q ""$PastaConfig"""
    return $true
}

# ============================================================
#   JANELA PRINCIPAL
# ============================================================
function Clarear($c, $q) { Cor ([Math]::Max(0, $c.R - $q)) ([Math]::Max(0, $c.G - $q)) ([Math]::Max(0, $c.B - $q)) }

$script:CoresBase = @{}

function Bloco-De($controle) {
    $c = $controle
    while ($c -and -not $script:CoresBase.ContainsKey($c)) { $c = $c.Parent }
    return $c
}

# Cria um "bloco" grande e clicável: desenho + título + explicação
function Novo-Bloco($pai, $titulo, $sub, $cor, $emoji, $valor, $largura, $altura, $aoClicar, [switch]$Destaque) {
    $t = New-Object System.Windows.Forms.Panel
    $t.Size = New-Object System.Drawing.Size($largura, $altura)
    $t.Margin = New-Object System.Windows.Forms.Padding(0, 0, 12, 12)
    $corTitulo = $script:Cor.Texto; $corSub = $script:Cor.Suave; $corIcone = $script:Cor.Texto
    $fonteIcone = 'Segoe UI Emoji'
    if (Visual-Profissional) {
        $cor = $script:Cor.Bloco; $corIcone = $script:Cor.Roxo
        if ($Destaque) { $cor = $script:Cor.Destaque; $corTitulo = $script:Cor.Branco; $corSub = Cor 214 228 245; $corIcone = $script:Cor.Branco }
        $glifo = $script:Glifos["$emoji"]
        if ($glifo -and (Tem-Icones-Windows)) { $emoji = "$glifo"; $fonteIcone = 'Segoe MDL2 Assets' }
    }
    $t.BackColor = $cor
    $t.Cursor = [System.Windows.Forms.Cursors]::Hand
    $t.Tag = $valor
    $script:CoresBase[$t] = $cor

    $tamEmoji = 24; $tamTitulo = $script:Tam.Bloco; $largIcone = 62; $xTexto = 74
    if ($Destaque) { $tamEmoji = 30; $tamTitulo = $script:Tam.Destaque }
    elseif ($largura -lt 320) { $tamEmoji = 18; $tamTitulo = $script:Tam.Corpo; $largIcone = 44; $xTexto = 52 }
    $ic = New-Object System.Windows.Forms.Label
    $ic.Text = $emoji
    $ic.Font = New-Object System.Drawing.Font($fonteIcone, $tamEmoji)
    $ic.AutoSize = $false
    $ic.TextAlign = 'MiddleCenter'
    $ic.Location = New-Object System.Drawing.Point(8, 0)
    $ic.Size = New-Object System.Drawing.Size($largIcone, $altura)
    $ic.BackColor = [System.Drawing.Color]::Transparent
    $ic.ForeColor = $corIcone

    $lt = New-Object System.Windows.Forms.Label
    $lt.Text = $titulo
    $lt.Font = Fonte $tamTitulo -Negrito
    $lt.ForeColor = $corTitulo
    $lt.BackColor = [System.Drawing.Color]::Transparent
    $lt.AutoSize = $false
    $lt.AutoEllipsis = $true
    $alturaTitulo = $tamTitulo * 2 + 6
    $yTitulo = [Math]::Max(4, [int](($altura - $alturaTitulo - 40) / 2) + 2)
    if ($largura -lt 320 -and -not $Destaque) { $alturaTitulo = [System.Windows.Forms.TextRenderer]::MeasureText('Ag', $lt.Font).Height + 2; $yTitulo = 8 }
    $lt.Location = New-Object System.Drawing.Point($xTexto, $yTitulo)
    $lt.Size = New-Object System.Drawing.Size(($largura - $xTexto - 8), $alturaTitulo)

    $ls = New-Object System.Windows.Forms.Label
    $ls.Text = $sub
    $ls.Font = Fonte $script:Tam.Corpo
    $ls.ForeColor = $corSub
    $ls.BackColor = [System.Drawing.Color]::Transparent
    $ls.AutoSize = $false
    $ySub = $yTitulo + $alturaTitulo
    $ls.Location = New-Object System.Drawing.Point(($xTexto + 1), $ySub)
    $ls.Size = New-Object System.Drawing.Size(($largura - $xTexto - 8), [Math]::Max(20, $altura - $ySub - 4))

    foreach ($x in @($t, $ic, $lt, $ls)) {
        $x.Tag = $valor
        $x.Cursor = [System.Windows.Forms.Cursors]::Hand
        $x.add_Click($aoClicar)
        $x.add_MouseEnter({ $b = Bloco-De $this; if ($b) { $b.BackColor = Clarear $script:CoresBase[$b] 16 } })
        $x.add_MouseLeave({
            $b = Bloco-De $this
            if ($b -and -not $b.ClientRectangle.Contains($b.PointToClient([System.Windows.Forms.Cursor]::Position))) { $b.BackColor = $script:CoresBase[$b] }
        })
    }
    $t.Controls.AddRange(@($lt, $ls, $ic))
    $pai.Controls.Add($t)
    return $t
}

# Janelinha com opções grandes. Devolve o "V" da opção escolhida.
function Escolher-Grande($titulo, $subtitulo, $opcoes, $Desenho = $null, $TextoExtra = $null, $ValorExtra = $null) {
    if (-not $script:Form) { return $null }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Consertar Impressora'
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.BackColor = $script:Cor.Fundo
    $f.Font = Fonte $script:Tam.Corpo
    $f.Icon = $script:Form.Icon

    $rt = Novo-Rotulo $titulo 24 18 $script:Tam.Secao -Negrito
    $rt.AutoSize = $false
    $rt.Size = New-Object System.Drawing.Size(520, (Altura-Texto $titulo $rt.Font 520))
    $f.Controls.Add($rt)
    $rs = Novo-Rotulo $subtitulo 26 ($rt.Bottom + 4) $script:Tam.Corpo -cor $script:Cor.Suave
    $rs.AutoSize = $false
    $rs.Size = New-Object System.Drawing.Size(518, (Altura-Texto $subtitulo $rs.Font 518))
    $f.Controls.Add($rs)
    $y = $rs.Bottom + 14
    if ($Desenho) {
        $pb = New-Object System.Windows.Forms.PictureBox
        $pb.Location = New-Object System.Drawing.Point(24, $y)
        $pb.Size = New-Object System.Drawing.Size(520, 108)
        $pb.BackColor = $script:Cor.Branco
        $pb.Tag = $Desenho
        $pb.add_Paint({ param($s, $ev) & $s.Tag $ev.Graphics $s.Width })
        $f.Controls.Add($pb)
        $y += 120
    }
    $fluxo = New-Object System.Windows.Forms.FlowLayoutPanel
    $fluxo.Location = New-Object System.Drawing.Point(24, $y)
    $altBloco = 80; $largBloco = 520; $linhas = $opcoes.Count
    $colunas = 1
    if ($opcoes.Count -gt 12) { $colunas = 3 }          # muitas opções: três colunas, para caber em telas baixas
    elseif ($opcoes.Count -gt 6) { $colunas = 2 }
    if ($colunas -gt 1) { $altBloco = 76; $largBloco = 300; $linhas = [Math]::Ceiling($opcoes.Count / $colunas) }
    elseif ($opcoes.Count -gt 5) { $altBloco = 66 }
    $passo = $altBloco + 12
    $largFluxo = 536; if ($colunas -gt 1) { $largFluxo = $colunas * (300 + 12) }
    $fluxo.Size = New-Object System.Drawing.Size($largFluxo, ($linhas * $passo))
    $fluxo.FlowDirection = 'LeftToRight'
    $fluxo.WrapContents = $true
    $f.Controls.Add($fluxo)
    foreach ($o in $opcoes) {
        [void](Novo-Bloco $fluxo $o.T $o.S $o.C $o.I $o.V $largBloco $altBloco { $j = $this.FindForm(); $j.Tag = $this.Tag; $j.DialogResult = 'OK' })
    }
    $y += $linhas * $passo

    $cancelar = New-Object System.Windows.Forms.Button
    $cancelar.Text = 'Voltar'
    $cancelar.DialogResult = 'Cancel'
    $largJanela = [Math]::Max(568, 24 + $largFluxo + 12)
    $cancelar.Location = New-Object System.Drawing.Point(($largJanela - 144), ($y + 4))
    $cancelar.Size = New-Object System.Drawing.Size(120, 40)
    $cancelar.FlatStyle = 'Flat'; $cancelar.FlatAppearance.BorderSize = 0
    $cancelar.BackColor = $script:Cor.Cinza; $cancelar.ForeColor = $script:Cor.Texto
    $cancelar.Font = Fonte $script:Tam.Corpo
    $f.Controls.Add($cancelar)
    $f.CancelButton = $cancelar
    if ($TextoExtra) {
        $extra = New-Object System.Windows.Forms.LinkLabel
        $extra.Text = $TextoExtra; $extra.Tag = $ValorExtra
        $extra.AutoSize = $true
        $extra.LinkColor = $script:Cor.Suave; $extra.ActiveLinkColor = $script:Cor.Vermelho
        $extra.Font = Fonte $script:Tam.Detalhe
        $extra.Location = New-Object System.Drawing.Point(26, ($y + 16))
        $extra.add_LinkClicked({ $j = $this.FindForm(); $j.Tag = $this.Tag; $j.DialogResult = 'OK' })
        $f.Controls.Add($extra)
    }
    $f.ClientSize = New-Object System.Drawing.Size($largJanela, ($y + 60))

    $r = $f.ShowDialog($script:Form)
    $v = $f.Tag
    $f.Dispose()
    if ($r -eq 'OK') { return $v }
    return $null
}

function Novo-Rotulo($texto, $x, $y, $tamanho = 10, [switch]$Negrito, $cor = $null) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $texto
    $l.AutoSize = $true
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $estilo = [System.Drawing.FontStyle]::Regular
    if ($Negrito) { $estilo = [System.Drawing.FontStyle]::Bold }
    $l.Font = Fonte $tamanho -Negrito:$Negrito
    if ($cor) { $l.ForeColor = $cor } else { $l.ForeColor = $script:Cor.Texto }
    return $l
}

function Executar($acao) {
    if ($script:Ocupado) { return }   # já tem uma ação acontecendo
    $script:Ocupado = $true
    $script:Blocos.Enabled = $false
    foreach ($l in @($script:LinkVersao, $script:LinkAtualizar)) { if ($l) { $l.Enabled = $false } }
    $script:Form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
    $script:Humor = 'pensando'; $script:Desenho.Invalidate()
    $script:Resumo.Text = 'Trabalhando... aguarde um instante.'
    $script:Log.Clear()
    try { & $acao } catch { Erro "Algo deu errado: $($_.Exception.Message)" }
    finally {
        $script:Ocupado = $false
        foreach ($l in @($script:LinkVersao, $script:LinkAtualizar)) { if ($l) { $l.Enabled = $true } }
        $script:Blocos.Enabled = $true
        $script:Form.Cursor = [System.Windows.Forms.Cursors]::Default
        Atualizar-Painel
    }
}

# Conserto com resposta simples no final
function Consertar-Amigavel {
    # Antes de tudo: o computador precisa estar no Wi-Fi em que a impressora foi configurada
    $atual = Nome-WiFi-Atual
    $agora = 'No momento, este computador não está conectado a nenhuma rede Wi-Fi.'
    if ($atual) { $agora = "No momento, este computador está conectado ao Wi-Fi ""$atual""." }
    Avisar ("Para continuar, este computador precisa estar conectado à mesma rede Wi-Fi em que a impressora foi configurada.`n`n" +
        "$agora`n`n" +
        "Se for preciso, conecte-o pelo ícone do Wi-Fi, ao lado do relógio (vale também para computadores que usam cabo de rede). Depois, clique em OK.")
    $r = Consertar-Inteligente
    $achados = @($r.Achados); $pendencias = @($r.Pendencias)

    if ($pendencias.Count -eq 0 -and $achados.Count -eq 0) {
        if (Perguntar ("Nenhum problema foi encontrado: a impressora parece pronta.`n`n" +
                "Se, mesmo assim, ela não imprimir, posso fazer um conserto mais completo " +
                "(reiniciar o serviço de impressão e limpar a fila).`n`nDeseja que eu faça isso?")) {
            $r = Consertar-Inteligente -Completo
            $achados = @($r.Achados); $pendencias = @($r.Pendencias)
        } else { return }
    }

    $texto = ''
    if ($achados.Count -gt 0) { $texto += "O que foi encontrado e consertado:`n" + (($achados | ForEach-Object { "✓ $_" }) -join "`n") + "`n`n" }
    if ($pendencias.Count -gt 0) {
        $texto += "O que você precisa fazer:`n"
        $n = 1
        foreach ($x in $pendencias) { $texto += "$n. $x`n"; $n++ }
        $texto += "`nDepois, clique novamente em ""Não está imprimindo""."
        Avisar $texto
        return
    }
    $texto += 'Não encontrei mais nenhum problema no computador.'
    if (Perguntar ($texto + "`n`nDeseja imprimir uma página de teste para conferir?")) {
        $alvo = Impressora-Padrao-Cim
        if (-not $alvo) { $alvo = Get-Cim (Get-Impressoras)[0].Name }
        Enviar-Teste $alvo.Name | Out-Null
    }
}

function Pagina-Teste-Amigavel {
    Pagina-Teste
}

function Mais-Opcoes {
    $txtVigia = 'Ligar o vigia'; $subVigia = 'Fica de olho na impressora e conserta sozinho.'
    if (Vigia-Ligado) { $txtVigia = 'Desligar o vigia'; $subVigia = 'Hoje ele está ligado, cuidando da impressora.' }
    $op = Escolher-Grande 'Mais opções' 'Para quando você precisar de algo a mais.' @(
        @{ T = 'Fila de impressão';               S = 'Ver o que está esperando e cancelar um documento.';  C = $script:Cor.Amarelo; I = '📋'; V = 'fila' },
        @{ T = 'Últimos consertos';               S = 'O que o programa encontrou e consertou.';            C = $script:Cor.Menta;   I = '📖'; V = 'historico' },
        @{ T = 'Escolher a impressora principal'; S = 'Ela sempre volta a ser a escolhida para imprimir.';    C = $script:Cor.Pessego; I = '⭐'; V = 'principal' },
        @{ T = 'Ligar pelo endereço (IP)';        S = 'Para impressoras Wi-Fi que desconectam com frequência.';      C = $script:Cor.Lavanda; I = '📶'; V = 'ip' },
        @{ T = 'Fixar o endereço no roteador';    S = 'Guia para a impressora nunca mudar de endereço.';    C = $script:Cor.Lavanda; I = '📌'; V = 'guiaip' },
        @{ T = 'Copiar diagnóstico';              S = 'Junta as informações para pedir ajuda.';             C = $script:Cor.Ceu;     I = '🩺'; V = 'diagnostico' },
        @{ T = $txtVigia;                         S = $subVigia;                                            C = $script:Cor.Menta;   I = '👀'; V = 'vigia' },
        @{ T = 'Atualizar os drivers';            S = 'Procura atualizações da impressora na internet.';    C = $script:Cor.Ceu;     I = '🔄'; V = 'drivers' },
        @{ T = 'Correções permanentes';           S = 'Ajusta o Windows para não derrubar a impressora.';   C = $script:Cor.Rosa;    I = '🛠'; V = 'correcoes' },
        @{ T = 'Abrir configurações da impressora'; S = 'A janela completa da própria impressora.';         C = $script:Cor.Cinza;   I = '⚙'; V = 'config' },
        @{ T = 'Procurar atualização do programa'; S = "Você está com a versão $($script:Versao)."; C = $script:Cor.Ceu; I = '⬇'; V = 'atualizar' },
        @{ T = 'Renomear uma impressora';         S = 'Troca o nome com que ela aparece no computador.';   C = $script:Cor.Pessego; I = '✏'; V = 'renomear' },
        @{ T = 'Remover uma impressora';          S = 'Abre a tela de impressoras do Windows para remover uma impressora.'; C = $script:Cor.Rosa; I = '🗑'; V = 'remover' }
    ) -TextoExtra 'Desinstalar o programa' -ValorExtra 'desinstalar'
    switch ($op) {
        'principal' { Escolher-Principal }
        'ip'        { Ligar-Por-IP }
        'vigia'     { Alternar-Vigia }
        'drivers'   { Atualizar-Drivers }
        'correcoes' { Correcoes-Permanentes }
        'renomear'  { Renomear-Impressora }
        'remover'   { Remover-Pela-Tela-Windows }
        'desinstalar' {
            if (Desinstalar-Programa) {
                $script:Fechando = $true
                try { $script:TravaJanela.ReleaseMutex() } catch { }
                $script:Form.Close()
            }
        }
        'fila'      { Ver-Fila }
        'historico' { Ultimos-Consertos }
        'guiaip'    { Guia-IP-Fixo }
        'diagnostico' { Copiar-Diagnostico }
        'atualizar' { Atualizar-Agora }
        'config'    {
            $p = Escolher-Impressora 'De qual impressora?'
            if ($p) { Start-Process rundll32.exe -ArgumentList "printui.dll,PrintUIEntry /e /n `"$($p.Name)`"" }
        }
    }
}

function Primeiro-Uso {
    $marca = Join-Path $PastaConfig 'configurado.txt'
    if (Test-Path $marca) { return }
    Set-Content -Path $marca -Value (Get-Date)
    Set-Content -Path (Join-Path $PastaConfig 'novidades-vistas.txt') -Value $script:Versao
    if (Perguntar "Olá! Deseja que eu ajuste o Windows para que a impressora não desconecte mais?`n`n(Recomendado)") {
        Correcoes-Permanentes
        $lista = Get-Impressoras
        if ($lista.Count -eq 1 -and -not (Test-Path $ArqPrincipal)) {
            Set-Content -Path $ArqPrincipal -Value $lista[0].Name
            Definir-Padrao $lista[0].Name | Out-Null
        }
        Avisar "Pronto! O Windows foi ajustado.`n`nReinicie o computador quando puder."
    }
    # O vigia só liga com o "Sim" da pessoa
    Set-Content -Path (Join-Path $PastaConfig 'perguntou-vigia.txt') -Value (Get-Date)
    if (Perguntar-Vigia) { Alternar-Vigia }
}

function Perguntar-Vigia {
    return (Perguntar ("Deseja ligar o vigia da impressora?`n`n" +
        "Ele fica ao lado do relógio, confere a impressora a cada dois minutos e conserta sozinho quando ela desconectar. " +
        "Para isso, o programa passa a iniciar junto com o Windows.`n`n" +
        "Você pode desligá-lo quando quiser em Mais opções."))
}

function Pilula-Estado($pilula, $faixa, $estado) {
    if ($estado -eq 'ok') {
        $pilula.Text = '✓ Pronta para imprimir'; $pilula.BackColor = $script:Cor.Menta; $pilula.ForeColor = $script:Cor.Verde
        $faixa.BackColor = $script:Cor.FaixaOk
    } elseif ($estado -eq 'ruim') {
        $pilula.Text = '✗ Não está respondendo'; $pilula.BackColor = $script:Cor.Rosa; $pilula.ForeColor = $script:Cor.Vermelho
        $faixa.BackColor = $script:Cor.FaixaRuim
    } else {
        $pilula.Text = '… verificando'; $pilula.BackColor = $script:Cor.Cinza; $pilula.ForeColor = $script:Cor.Suave
        $faixa.BackColor = $script:Cor.Cinza
    }
}

function Atualizar-Resumo {
    if ($script:TotalImpressoras -eq 0) {
        $script:Humor = 'triste'
        $script:Resumo.Text = 'Vamos instalar sua impressora? Clique em "Instalar impressora".'
    } elseif ($script:Pendentes.Count -gt 0 -and $script:Ruins -eq 0) {
        $script:Humor = 'pensando'
        $script:Resumo.Text = 'Verificando suas impressoras...'
    } elseif ($script:Ruins -eq 0) {
        $script:Humor = 'feliz'
        $script:Resumo.Text = 'Está tudo certo! Pode imprimir à vontade.'
    } else {
        $script:Humor = 'triste'
        $script:Resumo.Text = 'A impressora precisa de ajuda. Clique em "Não está imprimindo".'
    }
    $script:Desenho.Invalidate()
}

# Chamado pelo relógio: vê quais testes de rede já terminaram
function Conferir-Pings {
    $faltam = New-Object System.Collections.ArrayList
    foreach ($x in $script:Pendentes) {
        if ($x.Tentativa -eq 3) {
            # 3ª tentativa: portas de impressão (para impressoras que não respondem ao "ping")
            $conectou = $false; $todas = $true
            foreach ($t in $x.Tcp) {
                if ($t.T.IsCompleted -and -not $t.T.IsFaulted -and $t.C.Connected) { $conectou = $true }
                if (-not $t.T.IsCompleted) { $todas = $false }
            }
            if (-not $conectou -and -not $todas -and (Get-Date) -lt $x.Limite) { [void]$faltam.Add($x); continue }
            foreach ($t in $x.Tcp) { $t.C.Close() }
            if ($conectou) { Pilula-Estado $x.Pilula $x.Faixa 'ok' } else { Pilula-Estado $x.Pilula $x.Faixa 'ruim'; $script:Ruins++ }
            continue
        }
        if (-not $x.Tarefa.IsCompleted) { [void]$faltam.Add($x); continue }
        $ok = (-not $x.Tarefa.IsFaulted) -and ($x.Tarefa.Result.Status -eq 'Success')
        if (-not $ok -and $x.Tentativa -eq 1) {
            # 2ª chance (às vezes a impressora estava "acordando")
            $x.Tentativa = 2
            $x.Tarefa = (New-Object System.Net.NetworkInformation.Ping).SendPingAsync($x.Ip, 1500)
            [void]$faltam.Add($x)
            continue
        }
        if (-not $ok -and $x.Tentativa -eq 2) {
            $x.Tentativa = 3
            $x.Tcp = @(foreach ($porta in 9100, 631, 80) {
                $c = New-Object System.Net.Sockets.TcpClient
                [pscustomobject]@{ C = $c; T = $c.ConnectAsync($x.Ip, $porta) }
            })
            $x.Limite = (Get-Date).AddMilliseconds(2000)
            [void]$faltam.Add($x)
            continue
        }
        if ($ok) { Pilula-Estado $x.Pilula $x.Faixa 'ok' } else { Pilula-Estado $x.Pilula $x.Faixa 'ruim'; $script:Ruins++ }
    }
    $script:Pendentes = $faltam
    if ($faltam.Count -eq 0) { $script:RelogioPing.Stop() }
    Atualizar-Resumo
}

# Versão rápida: uma consulta só ao Windows e testes de rede em paralelo
# Busca as impressoras em segundo plano: a janela continua respondendo enquanto isso
function Atualizar-Painel {
    if ($script:CargaPainel) { $script:RecarregarPainel = $true; return }
    $script:RelogioPing.Stop()
    if ($script:Cartoes.Controls.Count -eq 0) {
        $script:Cartoes.Controls.Add((Novo-Rotulo 'Procurando suas impressoras...' 0 0 $script:Tam.Corpo -cor $script:Cor.Suave))
    }
    if (-not $script:EspacoPainel -or $script:EspacoPainel.RunspaceStateInfo.State -ne 'Opened') {
        $script:EspacoPainel = [runspacefactory]::CreateRunspace()
        $script:EspacoPainel.Open()
    }
    $ps = [powershell]::Create()
    $ps.Runspace = $script:EspacoPainel
    [void]$ps.AddScript({
        $lista = @(Get-CimInstance Win32_Printer | Where-Object { $_.Name -notmatch 'PDF|XPS|OneNote|Fax|Send To|Enviar para' } |
            Select-Object Name, PortName, WorkOffline, PrinterStatus, ExtendedPrinterStatus, DetectedErrorState, Default, DriverName)
        $portas = @{}
        foreach ($pt in Get-CimInstance Win32_TCPIPPrinterPort) { $portas[$pt.Name] = $pt.HostAddress }
        $filas = @{}
        foreach ($j in @(Get-CimInstance Win32_PrintJob)) { $n = ($j.Name -split ',')[0].Trim(); $filas[$n] = [int]$filas[$n] + 1 }
        @{ Lista = $lista; Portas = $portas; Filas = $filas }
    })
    $script:CargaPainel = [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() }
    $script:RelogioCarga.Start()
}

function Conferir-Carga {
    if (-not $script:CargaPainel -or -not $script:CargaPainel.H.IsCompleted) { return }
    $script:RelogioCarga.Stop()
    $r = $null
    try { $r = $script:CargaPainel.PS.EndInvoke($script:CargaPainel.H) | Select-Object -First 1 } catch { }
    $script:CargaPainel.PS.Dispose()
    $script:CargaPainel = $null
    if ($r) { Montar-Painel @($r.Lista) $r.Portas $r.Filas }
    if (-not $script:PreCarregado) { $script:PreCarregado = $true; Import-Module PrintManagement -ErrorAction SilentlyContinue }
    if ($script:RecarregarPainel) { $script:RecarregarPainel = $false; Atualizar-Painel }
}

function Montar-Painel($lista, $portas, $filas = @{}) {
    $script:RelogioPing.Stop()
    $script:Cartoes.SuspendLayout()
    $script:Cartoes.Controls.Clear()
    $script:TotalImpressoras = $lista.Count
    $script:Ruins = 0
    $script:Pendentes = New-Object System.Collections.ArrayList

    foreach ($p in $lista) {
        $ip = $portas[$p.PortName]
        if (-not $ip -and $p.PortName -match '(\d{1,3}\.){3}\d{1,3}') { $ip = $Matches[0] }
        $desligada = ($p.WorkOffline -eq $true -or $p.PrinterStatus -eq 7 -or $p.ExtendedPrinterStatus -eq 7 -or $p.ExtendedPrinterStatus -eq 8 -or (Erro-Fisico $p))

        # Cartão: uma informação por linha, alturas medidas pelo próprio texto
        $c = New-Object System.Windows.Forms.Panel
        $c.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 10)
        $c.BackColor = $script:Cor.Branco
        $larguraCartao = $script:Cartoes.ClientSize.Width - 22
        $faixa = New-Object System.Windows.Forms.Panel
        $faixa.Location = New-Object System.Drawing.Point(0, 0)
        $c.Controls.Add($faixa)

        $y = 10
        $nome = Novo-Rotulo $p.Name 16 $y $script:Tam.Corpo -Negrito
        $nome.AutoSize = $false
        $nome.AutoEllipsis = $true
        $altNome = [System.Windows.Forms.TextRenderer]::MeasureText('Ag', $nome.Font).Height + 2
        $nome.Size = New-Object System.Drawing.Size(($larguraCartao - 24), $altNome)
        $c.Controls.Add($nome)
        $y += $altNome + 2

        if ($p.Default) {
            $txtPrincipal = '♥ Impressora principal'; if (Visual-Profissional) { $txtPrincipal = '★ Impressora principal' }
            $principal = Novo-Rotulo $txtPrincipal 17 $y $script:Tam.Detalhe -cor $script:Cor.Roxo
            $c.Controls.Add($principal)
            $y += $principal.PreferredHeight + 4
        }

        $pilula = New-Object System.Windows.Forms.Label
        $pilula.AutoSize = $true
        $pilula.Padding = New-Object System.Windows.Forms.Padding(8, 3, 8, 3)
        $pilula.Font = Fonte $script:Tam.Detalhe -Negrito
        $pilula.Text = '✓ Pronta para imprimir'
        $pilula.Location = New-Object System.Drawing.Point(16, ($y + 2))
        $c.Controls.Add($pilula)
        $y += $pilula.PreferredSize.Height + 14

        $naFila = [int]$filas[$p.Name]
        if ($naFila -gt 0) {
            $txtFila = "$naFila documento na fila"; if ($naFila -gt 1) { $txtFila = "$naFila documentos na fila" }
            $rotFila = Novo-Rotulo "$txtFila (clique para ver)" 17 ($y - 8) $script:Tam.Detalhe -cor $script:Cor.Suave
            $c.Controls.Add($rotFila)
            $y += $rotFila.PreferredHeight + 6
        }
        # Clicar no cartão abre a fila daquela impressora
        foreach ($x in @($c) + @($c.Controls)) {
            $x.Tag = $p.Name
            $x.Cursor = [System.Windows.Forms.Cursors]::Hand
            $x.add_Click({ $n = "$($this.Tag)" -replace "'", "''"; Executar ([scriptblock]::Create("Ver-Fila '$n'")) })
        }

        $c.Size = New-Object System.Drawing.Size($larguraCartao, $y)
        $faixa.Size = New-Object System.Drawing.Size(6, $y)

        $conexao = "Porta $($p.PortName)"
        if ($p.PortName -like 'USB*') { $conexao = 'Cabo USB' }
        elseif ($p.PortName -like 'WSD*') { $conexao = 'Wi-Fi (modo WSD, instável)' }
        elseif ($ip) { $conexao = "Wi-Fi · IP $ip" }
        $script:Dicas.SetToolTip($c, $conexao)

        if ($desligada) { Pilula-Estado $pilula $faixa 'ruim'; $script:Ruins++ }
        elseif ($ip) {
            Pilula-Estado $pilula $faixa 'conferindo'
            $tarefa = $null
            try { $tarefa = (New-Object System.Net.NetworkInformation.Ping).SendPingAsync($ip, 1500) } catch { }
            if ($tarefa) { [void]$script:Pendentes.Add([pscustomobject]@{ Ip = $ip; Tarefa = $tarefa; Tentativa = 1; Pilula = $pilula; Faixa = $faixa; Tcp = $null; Limite = $null }) }
            else { Pilula-Estado $pilula $faixa 'ruim'; $script:Ruins++ }
        }
        else { Pilula-Estado $pilula $faixa 'ok' }
        $script:Cartoes.Controls.Add($c)
    }

    if ($lista.Count -eq 0) {
        $script:Cartoes.Controls.Add((Novo-Rotulo "Nenhuma impressora instalada.`nClique em ""Instalar impressora""." 0 0 $script:Tam.Corpo -cor $script:Cor.Suave))
    }
    $script:Cartoes.ResumeLayout()

    if (Vigia-Ligado) {
        $script:InfoVigia.Text = '♥ Vigia ligado: cuidando da impressora o tempo todo'
        if (Visual-Profissional) { $script:InfoVigia.Text = 'Vigia ligado: acompanhando a impressora o tempo todo' }
    }
    else { $script:InfoVigia.Text = '' }

    Atualizar-Resumo
    if ($script:Pendentes.Count -gt 0) { $script:RelogioPing.Start() }
}

function Montar-Janela {
    # --- Topo ---
    $topo = New-Object System.Windows.Forms.Panel
    $topo.Dock = 'Top'; $topo.Height = 130
    $topo.BackColor = $script:Cor.Topo
    $script:Form.Controls.Add($topo)
    if (Visual-Profissional) {
        $linha = New-Object System.Windows.Forms.Panel
        $linha.Dock = 'Bottom'; $linha.Height = 1; $linha.BackColor = $script:Cor.Cinza
        $topo.Controls.Add($linha)
    }

    # Botão para escolher o visual (fofo ou profissional): desenhado à mão, arredondado e nítido
    $botaoVisual = New-Object System.Windows.Forms.PictureBox
    $botaoVisual.Size = New-Object System.Drawing.Size(124, 38)
    $botaoVisual.Location = New-Object System.Drawing.Point(794, 16)
    $botaoVisual.BackColor = [System.Drawing.Color]::Transparent
    $botaoVisual.Cursor = [System.Windows.Forms.Cursors]::Hand
    $botaoVisual.Tag = $false
    $botaoVisual.add_Paint({ param($s, $ev) Desenhar-Botao-Visual $ev.Graphics $s.Width $s.Height ([bool]$s.Tag) })
    $botaoVisual.add_MouseEnter({ $this.Tag = $true; $this.Invalidate() })
    $botaoVisual.add_MouseLeave({ $this.Tag = $false; $this.Invalidate() })
    $botaoVisual.add_Click({ Escolher-Visual })
    $script:Dicas.SetToolTip($botaoVisual, 'Escolher entre o visual fofo e o profissional')
    $topo.Controls.Add($botaoVisual)

    $script:Humor = 'pensando'
    $script:Desenho = New-Object System.Windows.Forms.PictureBox
    $script:Desenho.Location = New-Object System.Drawing.Point(22, 12)
    $script:Desenho.Size = New-Object System.Drawing.Size(116, 106)
    $script:Desenho.BackColor = [System.Drawing.Color]::Transparent
    $script:Desenho.add_Paint({
        param($s, $ev)
        if (Visual-Profissional) { Desenhar-Marca $ev.Graphics } else { $ev.Graphics.TranslateTransform(3, 4); Desenhar-Impressora $ev.Graphics $script:Humor 1.0 }
    })
    $topo.Controls.Add($script:Desenho)

    $topo.Controls.Add((Novo-Rotulo 'Consertar Impressora' 150 14 $script:Tam.Titulo -Negrito))
    $script:Resumo = Novo-Rotulo 'Verificando suas impressoras...' 153 60 $script:Tam.Secao -Negrito -cor $script:Cor.Roxo
    $topo.Controls.Add($script:Resumo)
    $script:InfoVigia = Novo-Rotulo '' 155 96 $script:Tam.Detalhe -cor $script:Cor.Suave
    $script:InfoVigia.AutoSize = $false
    $script:InfoVigia.Size = New-Object System.Drawing.Size(520, 24)
    $topo.Controls.Add($script:InfoVigia)
    $linkVersao = New-Object System.Windows.Forms.LinkLabel
    $linkVersao.Text = "versão $($script:Versao)  ·  ⬇ Procurar atualização"
    $linkVersao.AutoSize = $true
    $linkVersao.Font = Fonte $script:Tam.Detalhe
    $linkVersao.LinkColor = $script:Cor.Roxo
    $linkVersao.ActiveLinkColor = $script:Cor.Texto
    $linkVersao.BackColor = [System.Drawing.Color]::Transparent
    $linkVersao.Location = New-Object System.Drawing.Point(690, 100)
    $linkVersao.add_LinkClicked({ Executar { Atualizar-Agora } })
    $topo.Controls.Add($linkVersao)
    $script:LinkVersao = $linkVersao
    $script:Dicas.SetToolTip($linkVersao, 'Confere na internet se existe uma versão nova do programa')

    # --- Pergunta + blocos grandes ---
    $script:Form.Controls.Add((Novo-Rotulo 'O que você precisa?' 22 144 $script:Tam.Secao -Negrito))
    $script:Blocos = New-Object System.Windows.Forms.FlowLayoutPanel
    $script:Blocos.Location = New-Object System.Drawing.Point(22, 180)
    $script:Blocos.Size = New-Object System.Drawing.Size(612, 384)
    $script:Form.Controls.Add($script:Blocos)

    $clique = { Executar $this.Tag }
    [void](Novo-Bloco $script:Blocos 'Não está imprimindo' 'Clique aqui e eu conserto tudo sozinho.' $script:Cor.Menta '🖨' { Consertar-Amigavel } 600 104 $clique -Destaque)
    [void](Novo-Bloco $script:Blocos 'Falhas ou listras' 'Teste e limpeza da cabeça de impressão.' $script:Cor.Lavanda '✨' { Manutencao } 294 84 $clique)
    [void](Novo-Bloco $script:Blocos 'Qualidade' 'Rápida, normal ou caprichada.' $script:Cor.Pessego '🎨' { Qualidade } 294 84 $clique)
    [void](Novo-Bloco $script:Blocos 'Página de teste' 'Para ver se está tudo bem.' $script:Cor.Amarelo '📄' { Pagina-Teste-Amigavel } 294 84 $clique)
    [void](Novo-Bloco $script:Blocos 'Instalar impressora' 'Abre a tela de impressoras do Windows.' $script:Cor.Ceu '➕' { Instalar-Pela-Tela-Windows } 294 84 $clique)
    [void](Novo-Bloco $script:Blocos 'Mais opções' 'Principal, vigia, drivers e outros ajustes.' $script:Cor.Cinza '⚙' { Mais-Opcoes } 600 64 $clique)

    # --- Minhas impressoras ---
    $script:Form.Controls.Add((Novo-Rotulo 'Minhas impressoras' 654 144 $script:Tam.Secao -Negrito))
    $script:Cartoes = New-Object System.Windows.Forms.FlowLayoutPanel
    $script:Cartoes.Location = New-Object System.Drawing.Point(654, 180)
    $script:Cartoes.Size = New-Object System.Drawing.Size(270, 340)
    $script:Cartoes.FlowDirection = 'TopDown'
    $script:Cartoes.WrapContents = $false
    $script:Cartoes.AutoScroll = $true
    $script:Form.Controls.Add($script:Cartoes)
    $atualizar = New-Object System.Windows.Forms.LinkLabel
    $script:LinkAtualizar = $atualizar
    $atualizar.Text = '↻ Atualizar impressoras'
    $atualizar.AutoSize = $true
    $atualizar.Font = Fonte $script:Tam.Corpo
    $atualizar.Location = New-Object System.Drawing.Point(654, 530)
    $atualizar.LinkColor = $script:Cor.Roxo
    $atualizar.add_LinkClicked({ Atualizar-Painel })
    $script:Form.Controls.Add($atualizar)

    # --- O que estou fazendo ---
    $script:Form.Controls.Add((Novo-Rotulo 'O que estou fazendo' 22 572 $script:Tam.Corpo -Negrito -cor $script:Cor.Suave))
    $moldura = New-Object System.Windows.Forms.Panel
    $moldura.Location = New-Object System.Drawing.Point(22, 598)
    $moldura.Size = New-Object System.Drawing.Size(902, 80)
    $moldura.BackColor = $script:Cor.Branco
    $moldura.Padding = New-Object System.Windows.Forms.Padding(12, 8, 6, 4)
    $script:Form.Controls.Add($moldura)
    $script:Log = New-Object System.Windows.Forms.RichTextBox
    $script:Log.Dock = 'Fill'
    $script:Log.ReadOnly = $true
    $script:Log.BorderStyle = 'None'
    $script:Log.BackColor = $script:Cor.Branco
    $script:Log.ForeColor = $script:Cor.Texto
    $moldura.Controls.Add($script:Log)

}

# Botão "Visual": cápsula arredondada com uma paletinha de três cores
function Desenhar-Botao-Visual($g, $w, $h, $emCima) {
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'ClearTypeGridFit'
    if (Visual-Profissional) {
        $fundo = $script:Cor.Branco; $borda = Cor 200 208 218; $texto = $script:Cor.Texto
        $pontos = @((Cor 24 90 170), (Cor 96 108 122), (Cor 22 128 72))
        if ($emCima) { $fundo = Cor 236 242 250; $borda = $script:Cor.Destaque }
    } else {
        $fundo = $script:Cor.Branco; $borda = Cor 232 190 214; $texto = $script:Cor.Roxo
        $pontos = @((Cor 240 150 190), (Cor 176 150 230), (Cor 120 205 170))
        if ($emCima) { $fundo = Cor 255 240 247; $borda = Cor 214 150 190 }
    }
    $r = $h - 4
    $caminho = New-Object System.Drawing.Drawing2D.GraphicsPath
    $caminho.AddArc(1, 1, $r, $r, 90, 180)
    $caminho.AddArc(($w - $r - 2), 1, $r, $r, 270, 180)
    $caminho.CloseFigure()
    $pincel = New-Object System.Drawing.SolidBrush($fundo)
    $caneta = New-Object System.Drawing.Pen($borda, 1.5)
    $g.FillPath($pincel, $caminho)
    $g.DrawPath($caneta, $caminho)
    # paletinha (três bolinhas) e texto centralizados juntos no botão
    $fonte = Fonte $script:Tam.Corpo -Negrito
    $rotulo = 'Visual  ▾'
    $largTexto = [System.Windows.Forms.TextRenderer]::MeasureText($g, $rotulo, $fonte, (New-Object System.Drawing.Size(500, $h)), [System.Windows.Forms.TextFormatFlags]::NoPadding).Width
    $inicio = [int](($w - (20 + 9 + $largTexto)) / 2)
    $cx = $inicio + 10; $cy = [int]($h / 2)
    $pos = @(@(-6, -3), @(0, 4), @(6, -3))
    for ($n = 0; $n -lt 3; $n++) {
        $b = New-Object System.Drawing.SolidBrush($pontos[$n])
        $g.FillEllipse($b, ($cx + $pos[$n][0] - 4), ($cy + $pos[$n][1] - 4), 8, 8)
        $b.Dispose()
    }
    $area = New-Object System.Drawing.Rectangle(($inicio + 29), 0, ($largTexto + 6), $h)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $rotulo, $fonte, $area, $texto,
        ([System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::NoPadding))
    $fonte.Dispose(); $pincel.Dispose(); $caneta.Dispose(); $caminho.Dispose()
}

# Marca sóbria para o visual profissional: quadrado azul com uma impressora branca
function Desenhar-Marca($g) {
    $g.SmoothingMode = 'AntiAlias'
    $azul = New-Object System.Drawing.SolidBrush((Cor 24 90 170))
    $branco = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $caminho = New-Object System.Drawing.Drawing2D.GraphicsPath
    $x = 14; $y = 10; $l = 86; $r = 18
    $caminho.AddArc($x, $y, $r, $r, 180, 90); $caminho.AddArc($x + $l - $r, $y, $r, $r, 270, 90)
    $caminho.AddArc($x + $l - $r, $y + $l - $r, $r, $r, 0, 90); $caminho.AddArc($x, $y + $l - $r, $r, $r, 90, 90)
    $caminho.CloseFigure()
    $g.FillPath($azul, $caminho)
    $g.FillRectangle($branco, 41, 26, 32, 14)                     # papel saindo
    $g.FillRectangle($branco, 31, 43, 52, 26)                     # corpo
    $g.FillRectangle($azul, 39, 58, 36, 4)                        # abertura
    $g.FillRectangle($branco, 41, 64, 32, 16)                     # papel impresso
    $g.FillRectangle($azul, 46, 69, 22, 2); $g.FillRectangle($azul, 46, 74, 16, 2)
    $azul.Dispose(); $branco.Dispose(); $caminho.Dispose()
}

# Janelinha para escolher o visual; a troca acontece na hora, sem fechar o programa
function Escolher-Visual {
    if ($script:Ocupado) { Avisar 'Aguarde terminar o que estou fazendo e tente de novo.'; return }
    $subFofo = 'Colorido, com tons pastéis e desenhos.'; $subPro = 'Sóbrio, com cores neutras e ícones discretos.'
    if (Visual-Profissional) { $subPro += ' (em uso)' } else { $subFofo += ' (em uso)' }
    $op = Escolher-Grande 'Qual visual você prefere?' 'Muda apenas a aparência; o programa funciona do mesmo jeito.' @(
        @{ T = 'Fofo';         S = $subFofo; C = $script:Cor.Rosa;  I = '🌸'; V = 'fofo' },
        @{ T = 'Profissional'; S = $subPro;  C = $script:Cor.Cinza; I = '💼'; V = 'profissional' }
    )
    if (-not $op -or $op -eq $script:Visual) { return }
    Set-Content -Path $ArqVisual -Value $op
    # Remonta a janela logo depois que este clique terminar
    $script:VisualNovo = $op
    $t = New-Object System.Windows.Forms.Timer
    $t.Interval = 30
    $t.add_Tick({
        $this.Stop()
        Trocar-Visual $script:VisualNovo
        $this.Dispose()
    })
    $t.Start()
}

function Trocar-Visual($qual) {
    $f = $script:Form
    $script:RelogioPing.Stop()
    Aplicar-Visual $qual
    $f.SuspendLayout()
    $f.Icon = Icone-Do-Visual
    Aplicar-Icones-Do-Sistema
    $antigos = @($f.Controls)
    $f.Controls.Clear()
    foreach ($c in $antigos) { try { $c.Dispose() } catch { } }
    $script:CoresBase.Clear()
    $f.BackColor = $script:Cor.Fundo
    Montar-Janela
    $f.ResumeLayout()
    $nomeVisual = 'fofo'; if (Visual-Profissional) { $nomeVisual = 'profissional' }
    Escrever "Visual $nomeVisual aplicado." $script:Cor.Texto
    Atualizar-Painel
}

function Abrir-Janela {
    $criado = $false
    $script:TravaJanela = New-Object System.Threading.Mutex($true, 'Global\ConsertarImpressoraJanela', [ref]$criado)
    if (-not $criado) {
        Remove-Item -LiteralPath $ArqTentativa -Force -ErrorAction SilentlyContinue   # já está aberto: não é erro
        [void][System.Windows.Forms.MessageBox]::Show('O Consertar Impressora já está aberto.', 'Consertar Impressora')
        exit
    }
    Corrigir-Inicio
    Registrar-Desinstalador
    Copiar-Para-Config

    [System.Windows.Forms.Application]::EnableVisualStyles()
    $f = New-Object System.Windows.Forms.Form
    $script:Form = $f
    $f.Text = 'Consertar Impressora'
    $f.ClientSize = New-Object System.Drawing.Size(940, 690)
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedSingle'
    $f.MaximizeBox = $false
    $f.BackColor = $script:Cor.Fundo
    $f.Font = Fonte $script:Tam.Corpo
    $f.Icon = Icone-Do-Visual
    Aplicar-Icones-Do-Sistema
    $script:Dicas = New-Object System.Windows.Forms.ToolTip
    $script:Pendentes = New-Object System.Collections.ArrayList
    $script:RelogioPing = New-Object System.Windows.Forms.Timer
    $script:RelogioPing.Interval = 150
    $script:RelogioPing.add_Tick({ Conferir-Pings })
    $script:RelogioCarga = New-Object System.Windows.Forms.Timer
    $script:RelogioCarga.Interval = 80
    $script:RelogioCarga.add_Tick({ Conferir-Carga })

    Montar-Janela
    # Se o vigia instalar uma versão nova com a janela aberta, avisa no topo
    $script:RelogioVersao = New-Object System.Windows.Forms.Timer
    $script:RelogioVersao.Interval = 60000
    $script:RelogioVersao.add_Tick({
        $inst = Versao-De-Arquivo $ArqInstalado
        if ($inst -gt [version]$script:Versao) {
            $script:LinkVersao.Text = "Versão $inst disponível. Clique para reabrir"
            $script:LinkVersao.Location = New-Object System.Drawing.Point(660, 100)
            $script:RelogioVersao.Stop()
        }
    })
    $script:RelogioVersao.Start()

    $f.add_Shown({
        Marcar-Estavel
        Escrever 'Olá! Escolha acima o que você precisa.' $script:Cor.Texto
        $voltou = Aviso-Voltou
        if ($voltou) { Aviso $voltou }
        Atualizar-Painel
        if (-not (Test-Path (Join-Path $PastaConfig 'configurado.txt'))) { Executar { Primeiro-Uso } }
        else { Mostrar-Novidades }
    })

    # Ao fechar a janela, o programa continua perto do relógio
    $f.add_FormClosing({
        if ($script:Fechando) { return }
        if (Vigia-Ligado) { Garantir-Vigia -Boasvindas; return }
        $marca = Join-Path $PastaConfig 'perguntou-vigia.txt'
        if (Test-Path $marca) { return }
        Set-Content -Path $marca -Value (Get-Date)
        if (Perguntar-Vigia) { Alternar-Vigia }
    })

    [void]$f.ShowDialog()
    exit
}

# ============================================================
#   INÍCIO
# ============================================================
if ($Desinstalar) { [System.Windows.Forms.Application]::EnableVisualStyles(); Desinstalar-Programa | Out-Null; exit }
if ($Vigiar) { Iniciar-Vigia }
if ($Auto) { Consertar; Marcar-Estavel; exit }
Abrir-Janela
