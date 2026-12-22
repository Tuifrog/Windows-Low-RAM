# Windows Low RAM 2.0 — CPU, RAM & Disco

Uma única ferramenta PowerShell que reúne **Windows-Low-RAM**, **Defender-Low-CPU** e **Windows-Low-Disk**. Projetada especialmente para PCs antigos com Windows 10/11, pouca memória e HD mecânico. Não instala processos residentes nem requer bibliotecas externas.

![Diagrama dos três perfis de otimização: CPU, RAM e disco](docs/otimizacoes.svg)

> **Versão experimental:** as configurações individuais foram trabalhadas anteriormente, mas a integração ainda precisa de validação de aplicação e restauração em Windows real. Os diagramas mostram o funcionamento, não medições de desempenho. Não há garantia de redução fixa de CPU, RAM ou atividade do disco.

## Como usar

Requisitos: Windows 10/11, Windows PowerShell 5.1, permissões de administrador. Recomenda-se um backup dos arquivos importantes e um ponto de restauração. Em computadores corporativos, respeite as políticas do administrador.

1. Baixe [Windows-Low-RAM.ps1](Windows-Low-RAM.ps1) pelo botão **Raw/Download** do GitHub.
2. Abra o **Windows PowerShell como administrador** na pasta do arquivo.
3. Revise o código antes de desbloqueá-lo. A execução sem argumentos só mostra o estado.

```powershell
Unblock-File .\Windows-Low-RAM.ps1
.\Windows-Low-RAM.ps1 -Mode Status
```

### Simular e aplicar o perfil completo

```powershell
.\Windows-Low-RAM.ps1 -Mode Apply -WhatIf
.\Windows-Low-RAM.ps1 -Mode Apply
```

O primeiro comando não grava configurações ou backup. O segundo aplica os ajustes disponíveis, salva o estado anterior e verifica os valores. Reinicie quando conveniente e execute `-Mode Status` novamente. Se algum item apresentar erro, a ferramenta informa aplicação parcial e preserva o backup.

Para incluir também a desativação da tarefa opcional Dell ou mudar a meta de CPU:

```powershell
.\Windows-Low-RAM.ps1 -Mode Apply -CPUPercent 15 -DisableDellUpdateTask
```

Use `-SkipDefender` se quiser preservar todas as preferências de antivírus atuais. Sem esse parâmetro, o perfil anterior Defender-Low-CPU é aplicado quando o Microsoft Defender e a proteção em tempo real estão ativos e os parâmetros estão disponíveis.

## O que é desativado

| Item | Ação persistente | Efeito e limite |
|---|---|---|
| SysMain | Parar e desativar serviço | Reduz pré-carregamento em segundo plano; pode piorar a abertura de apps e tornar a compactação de memória indisponível. |
| WSearch | Parar e desativar serviço | Reduz indexação de arquivos; buscas podem ficar mais lentas ou incompletas. |
| DellClientManagementService | Parar e desativar, se instalado | Reduz serviços auxiliares Dell; pode afetar suporte/gerenciamento. |
| DellTechHub | Parar e desativar, se instalado | Reduz atividades de suporte Dell; pode afetar seus recursos. |
| SupportAssistAgent | Parar e desativar, se instalado | Reduz atividades do SupportAssist. |
| Dell SupportAssistAgent AutoUpdate | Desativar apenas com `-DisableDellUpdateTask` e se presente | Pode impedir atualizações automáticas do SupportAssist; mantenha drivers e firmware atualizados manualmente. |
| Delivery Optimization P2P | `DODownloadMode=0` | Impede compartilhamento entre PCs; downloads oficiais continuam disponíveis. |
| Temporizador do HD na tomada | 0 segundos (nunca), plano ativo | Evita espera para retomar a rotação; pode aumentar o consumo de energia. Não altera o temporizador na bateria nem o estacionamento por firmware. |

A lista de serviços é fixa e não inclui serviços de segurança, Windows Update, BITS, drivers ou serviços de terceiros não identificados. DiagTrack não é alterado.

## O que é otimizado / ativado — Defender

| Preferência nativa | Valor do perfil padrão |
|---|---|
| `ScanAvgCPULoadFactor` | **10%**, ajustável de 5 a 100 |
| `EnableLowCpuPriority` | True — prioridade baixa |
| `DisableCpuThrottleOnIdleScans` | False — mantém a limitação durante ociosidade |
| `ScanOnlyIfIdleEnabled` | True — verificações agendadas quando ocioso |
| `ScanParameters` | QuickScan — verificação rápida agendada |

A meta de CPU é **uma orientação média do mecanismo de verificações compatíveis**, não um teto rígido do processo MsMpEng.exe, do uso total de CPU ou de I/O. Verificações agendadas podem demorar mais ou ser adiadas. O perfil não cria exclusões, não desativa proteção em tempo real e não muda o agendamento de horário ou as políticas de recuperação de verificações.

Políticas de organização e proteção contra adulteração podem impedir modificações. Não desative proteções para contornar erros.

## O que é preservado

- Windows Update, BITS e o download de atualizações oficiais.
- Microsoft Defender, proteção em tempo real, firewall e atualizações de segurança.
- Arquivo de paginação, drivers e arquivos do usuário.
- Temporizador de disco na bateria e os demais planos de energia.
- Configuração de compactação de memória não é alterada diretamente: desativar SysMain pode afetá-la, como observado em testes anteriores. Caso isso piore a pressão de RAM, restaure o perfil.
- Backups anteriores do Windows-Low-RAM, Defender-Low-CPU e Windows-Low-Disk.

## Diagnóstico e manutenção

| Modo | Função |
|---|---|
| Status (padrão) | Serviços, política P2P, temporizador AC, MMAgent, paginação, saúde dos discos, RAM, processos e Defender. |
| Measure | Média e pico de CPU, atividade do disco e RAM durante a coleta; processos de maior CPU e itens de inicialização. |
| Analyze | CHKDSK online e análise de fragmentação do disco do sistema, sem reparação forçada. |
| Optimize | Manutenção manual com confirmação; Windows seleciona a otimização adequada para a mídia com `defrag /O`. |
| Restore | Restaura configurações anteriores à primeira aplicação da v2. |

```powershell
.\Windows-Low-RAM.ps1 -Mode Measure -SampleSeconds 60
.\Windows-Low-RAM.ps1 -Mode Analyze
```

O contador bruto de disco e CPU por processo pode passar de 100%; não é o mesmo que o tempo ativo exibido pelo Gerenciador de Tarefas. Compare medições com o mesmo tempo de coleta, carga e condições de temperatura.

Se houver fragmentação importante ou manutenção necessária, **faça backup dos arquivos, confira SMART e integridade do sistema**, conecte o notebook à tomada e só então execute:

```powershell
.\Windows-Low-RAM.ps1 -Mode Optimize
```

A manutenção do sistema de arquivos não é reversível pelo backup de configurações e **não é executada automaticamente** no Apply. Em HD já otimizado, não há necessidade de repetir desfragmentação.

## Backup e restauração

![Fluxo de simulação, backup, aplicação, verificação e restauração](docs/fluxo.svg)

O backup da v2 fica em:

`C:\ProgramData\Windows-Low-RAM\unified-v2.json`

O arquivo guarda o primeiro estado encontrado de cada item que será alterado. Reaplicar não sobrescreve esse estado. O plano de energia é identificado pelo GUID. Não edite ou exclua o backup.

```powershell
.\Windows-Low-RAM.ps1 -Mode Restore -WhatIf
.\Windows-Low-RAM.ps1 -Mode Restore
```

Se houver falha parcial, o arquivo é mantido para nova tentativa. Após a restauração bem-sucedida, ele é arquivado. A restauração procura recompor configurações e o estado dos serviços; o Windows pode reiniciar serviços conforme seus próprios gatilhos.

**Migração:** em um PC já otimizado pelas versões anteriores, o backup v2 reflete o estado atual, não o padrão de fábrica. Os backups legados não são mesclados automaticamente. Para voltar ao estado de antes dessas ferramentas, primeiro restaure a v2 e depois utilize os respectivos scripts/versões anteriores, em ordem inversa à aplicação. O histórico Git mantém a v1.1. O [Defender-Low-CPU original](https://github.com/Tuifrog/Defender-Low-CPU) continua disponível.

## Referências oficiais

- [Preferências do Microsoft Defender](https://learn.microsoft.com/powershell/module/defender/set-mppreference)
- [Política de Delivery Optimization](https://learn.microsoft.com/windows/deployment/do/waas-delivery-optimization-reference)
- [Powercfg](https://learn.microsoft.com/windows-hardware/design/device-experiences/powercfg-command-line-options)
- [Otimização de unidades](https://learn.microsoft.com/windows-server/administration/windows-commands/defrag)

Consulte também o [CHANGELOG.md](CHANGELOG.md).
