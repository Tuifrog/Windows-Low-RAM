# Windows Low RAM

Script PowerShell para reduzir atividades auxiliares em computadores antigos com Windows 10/11, com backup e restauração. Não desativa o Microsoft Defender nem o Windows Update e não instala processos residentes.

## Requisitos

- Windows PowerShell 5.1 ou superior, com os módulos nativos de gerenciamento do Windows.
- Executar como administrador.

## Uso — v1.1

Baixe o arquivo da página de Releases. Abra o PowerShell como administrador na pasta do download. Revise o código antes de desbloquear o arquivo.

```powershell
Unblock-File .\Windows-Low-RAM-v1.1.ps1
.\Windows-Low-RAM-v1.1.ps1 -Mode Status
```

Aplicar o perfil padrão (serviços auxiliares Dell, se instalados):

```powershell
.\Windows-Low-RAM-v1.1.ps1 -Mode Apply
```

Simular as opções adicionais:

```powershell
.\Windows-Low-RAM-v1.1.ps1 -Mode Apply -DisableSearchIndex -DisableSysMain -DisableDellUpdateTask -WhatIf
```

Para aplicar as opções, retire `-WhatIf` se estiver de acordo com os efeitos. A indexação pode ficar indisponível ou mais lenta; desativar SysMain pode prejudicar a abertura de aplicativos, especialmente em HDD. Desativar os componentes Dell impede funções de suporte e atualização automática desses componentes.

Diagnosticar o sistema em repouso (60 amostras, com intervalo de um segundo mais o tempo de coleta):

```powershell
.\Windows-Low-RAM-v1.1.ps1 -Mode Measure -SampleSeconds 60
```

Restaurar configurações salvas:

```powershell
.\Windows-Low-RAM-v1.1.ps1 -Mode Restore
```

O backup fica em `%ProgramData%\Windows-Low-RAM`. Ele é baseado no estado encontrado antes da primeira alteração de cada item, não necessariamente no padrão de fábrica. Não exclua os arquivos de backup.

## Situação da versão

A v1.0.1 teve aplicação confirmada em um Dell Inspiron 3421. A v1.1 adiciona diagnóstico e controle da tarefa de atualização Dell, mas ainda precisa de testes em Windows real, inclusive de restauração. Os ganhos de memória e CPU dependem do sistema; não há economia garantida.

Consulte [CHANGELOG.md](CHANGELOG.md).
