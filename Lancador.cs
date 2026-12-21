using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Windows.Forms;

[assembly: AssemblyTitle("Consertar Impressora")]
[assembly: AssemblyProduct("Consertar Impressora")]
[assembly: AssemblyDescription("Reconecta, instala e vigia impressoras")]
[assembly: AssemblyVersion("2.17.0.0")]

// O "Consertar Impressora.exe" só abre o programa (ConsertarImpressora.ps1) no PowerShell do Windows.
//
// Ele faz tudo às claras:
//  - pede permissão de administrador pela janela normal do Windows (UAC);
//  - guarda o ConsertarImpressora.ps1 em C:\ProgramData\ConsertarImpressora;
//  - abre o programa com o powershell.exe de verdade, que aparece com esse nome no Gerenciador de Tarefas.
//
// Ele NÃO roda o PowerShell escondido dentro de si mesmo, NÃO usa a política "Bypass",
// NÃO se copia para outras pastas e NÃO liga nada para iniciar com o Windows.
// O início com o Windows (vigia) só existe se a pessoa aceitar, dentro do programa.
class Lancador
{
    const string Titulo = "Consertar Impressora";

    static Version VersaoDoTexto(TextReader leitor)
    {
        string linha;
        while ((linha = leitor.ReadLine()) != null)
        {
            Match m = Regex.Match(linha, @"^\$script:Versao = '([\d.]+)'");
            if (m.Success) return new Version(m.Groups[1].Value);
        }
        return new Version(0, 0);
    }

    static Version VersaoDoArquivo(string arquivo)
    {
        try { using (StreamReader r = new StreamReader(arquivo)) return VersaoDoTexto(r); }
        catch { return new Version(0, 0); }
    }

    static byte[] Recurso(string nome)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(nome))
        using (MemoryStream m = new MemoryStream()) { s.CopyTo(m); return m.ToArray(); }
    }

    static bool EhAdministrador()
    {
        return new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
    }

    static string Aspas(string a)
    {
        return a.Contains(" ") ? "\"" + a + "\"" : a;
    }

    // Guarda o programa na pasta dele (C:\ProgramData\ConsertarImpressora).
    // Uma versão mais nova que já esteja lá (baixada pela atualização assinada) é mantida.
    static string Preparar()
    {
        string pasta = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "ConsertarImpressora");
        Directory.CreateDirectory(pasta);
        string script = Path.Combine(pasta, "ConsertarImpressora.ps1");

        byte[] embutido = Recurso("ConsertarImpressora.ps1");
        Version vEmbutida;
        using (StreamReader r = new StreamReader(new MemoryStream(embutido))) vEmbutida = VersaoDoTexto(r);
        if (!File.Exists(script) || vEmbutida > VersaoDoArquivo(script)) File.WriteAllBytes(script, embutido);

        string icone = Path.Combine(pasta, "icone.ico");
        if (!File.Exists(icone)) File.WriteAllBytes(icone, Recurso("icone.ico"));
        return script;
    }

    // Abre o programa no powershell.exe do Windows, de forma comum.
    // "RemoteSigned" é a política padrão do Windows Server: arquivos do próprio computador podem rodar,
    // arquivos baixados da internet só se tiverem assinatura. A janela preta do console não aparece porque
    // o programa tem a sua própria janela; o processo continua visível como "Windows PowerShell".
    static void Rodar(string script, string[] args)
    {
        string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
            @"WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(powershell)) powershell = "powershell.exe";

        string argumentos = "-NoProfile -ExecutionPolicy RemoteSigned -File " + Aspas(script) + " -PeloPowerShell";
        foreach (string a in args)
        {
            string nome = a.TrimStart('-', '/');
            if (Regex.IsMatch(nome, @"^[A-Za-z]+$")) argumentos += " -" + nome;
        }

        ProcessStartInfo info = new ProcessStartInfo(powershell, argumentos);
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.WorkingDirectory = Path.GetDirectoryName(script);
        // Conta ao programa onde está este .exe (usado só se a pessoa ligar o vigia)
        info.EnvironmentVariables["CONSERTAR_IMPRESSORA_EXE"] = Assembly.GetExecutingAssembly().Location;
        Process.Start(info);
    }

    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            if (!EhAdministrador())
            {
                // Pede permissão pela janela normal do Windows (UAC)
                ProcessStartInfo info = new ProcessStartInfo(Assembly.GetExecutingAssembly().Location,
                    string.Join(" ", args.Select(Aspas).ToArray()));
                info.UseShellExecute = true;
                info.Verb = "runas";
                Process.Start(info);
                return 0;
            }
            Rodar(Preparar(), args);
        }
        catch (System.ComponentModel.Win32Exception)
        {
            MessageBox.Show("Para consertar a impressora, o programa precisa de permissão.\n\nAbra-o novamente e clique em \"Sim\" quando o Windows solicitar.",
                Titulo, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Não foi possível abrir o programa:\n\n" + ex.Message, Titulo, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        return 0;
    }
}
