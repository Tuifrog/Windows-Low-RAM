# Changelog

## v2.0.0 — experimental

- Unifica os perfis Windows-Low-RAM, Defender-Low-CPU e Windows-Low-Disk em um script.
- Aplica SysMain, Search, serviços auxiliares Dell, política P2P e temporizador de disco AC.
- Reúne cinco preferências de verificação do Defender com meta média padrão de 10%.
- Mantém tarefa Dell opcional, simulação WhatIf, Status/Measure, análise e otimização manual de disco.
- Backup v2 independente, preservação de backups legados, verificação e indicação de falha parcial.
- README ilustrado e documentação de efeitos colaterais e restauração.

Validação: revisão estática e conferência de documentação; integração e restauração ainda aguardam teste em Windows real.

## v1.1.0 — experimental

- Preserva o perfil padrão e as opções de Windows Search e SysMain.
- Adiciona a opção de desativar a tarefa Dell SupportAssistAgent AutoUpdate, com backup do estado habilitado.
- Adiciona o modo Measure para amostrar CPU, atividade do disco e RAM.
- Exibe os processos com maior consumo instantâneo de CPU e aplicativos de inicialização.
- Mantém a leitura corrigida do backup da v1.0.1.
- Mantém Defender, Windows Update e drivers sem alterações.

Validação: a aplicação da v1.0.1 foi confirmada em Windows; a v1.1 e a restauração ainda aguardam teste real.

## v1.0.1

- Corrige a interpretação do array JSON do backup no Windows PowerShell 5.1.

## v1.0.0

- Perfil de serviços auxiliares Dell e opções de indexação e SysMain.
- Modos Apply, Status e Restore, com backup e simulação WhatIf.

