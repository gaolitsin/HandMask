# HANDMASK

Versão atualizada da rede social HANDMASK, reaproveitando o projeto Supabase que já era usado pela VHORIC.

## Arquivos
- `index.html`: site responsivo com login por e-mail/senha e Google, feed, publicações com fotos, curtidas, comentários, republicações e cards para download.
- `handmask_setup.sql`: configuração idempotente das tabelas, políticas RLS, buckets e sistema de seguidores. Não apaga os usuários nem os dados existentes.
- `404.html`: fallback do GitHub Pages para permitir abrir links diretos de perfis como `/HandMask/@gaolits`.

## Publicar
1. Faça backup do projeto Supabase.
2. No projeto Supabase já existente, abra SQL Editor e execute `handmask_setup.sql` uma vez. Não crie outro projeto.
3. Envie `index.html`, `404.html` e `handmask_setup.sql` para a raiz do repositório GitHub Pages.
4. Em Supabase > Authentication > URL Configuration, mantenha o domínio publicado em Site URL e Redirect URLs. O callback Google continua sendo `https://deaoogdikqlgeftfonzx.supabase.co/auth/v1/callback`.
5. No Google Cloud OAuth Branding, defina o nome visível do app como HANDMASK.

## Perfil
- O usuário pode editar nome, arroba, bio e foto.
- A contagem de seguidores/seguindo é calculada pela tabela `follows`.
- O link público do perfil segue o formato `https://SEU-USUARIO.github.io/HandMask/@arroba`.
- O `404.html` é necessário porque o GitHub Pages não oferece roteamento de SPA nativamente. Ele permite carregar o app em caminhos de perfil.

## Segurança
A chave `sb_publishable_...` no HTML é pública. Nunca coloque uma chave `service_role` no navegador. As políticas RLS restringem edição de perfil, publicação e uploads ao usuário autenticado.
