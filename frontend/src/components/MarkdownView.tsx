import ReactMarkdown from 'react-markdown';
import remarkGfm from 'remark-gfm';

interface Props {
  content: string;
  className?: string;
}

export function MarkdownView({ content, className = '' }: Props) {
  return (
    <div className={`space-y-2 text-xs leading-relaxed text-zinc-800 break-words ${className}`}>
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          h1: ({ children }) => (
            <h1 className="mt-2 first:mt-0 text-sm font-semibold text-zinc-900">{children}</h1>
          ),
          h2: ({ children }) => (
            <h2 className="mt-2 first:mt-0 text-[13px] font-semibold text-zinc-900">{children}</h2>
          ),
          h3: ({ children }) => (
            <h3 className="mt-1.5 first:mt-0 text-xs font-semibold text-zinc-900">{children}</h3>
          ),
          p: ({ children }) => <p className="leading-relaxed">{children}</p>,
          strong: ({ children }) => (
            <strong className="font-semibold text-zinc-950">{children}</strong>
          ),
          ul: ({ children }) => <ul className="list-disc space-y-1 pl-4">{children}</ul>,
          ol: ({ children }) => <ol className="list-decimal space-y-1 pl-4">{children}</ol>,
          li: ({ children }) => <li className="leading-relaxed">{children}</li>,
          blockquote: ({ children }) => (
            <blockquote className="border-l-2 border-zinc-300 pl-2.5 text-zinc-600">
              {children}
            </blockquote>
          ),
          hr: () => <hr className="my-2 border-zinc-200" />,
          a: ({ href, children }) => (
            <a
              href={href}
              target="_blank"
              rel="noreferrer"
              className="text-sky-700 underline underline-offset-2 hover:text-sky-900"
            >
              {children}
            </a>
          ),
          code: ({ className: codeClass, children }) => {
            const isBlock = Boolean(codeClass);
            if (isBlock) {
              return <code className="font-mono text-[11px]">{children}</code>;
            }
            return (
              <code className="rounded bg-zinc-200/70 px-1 py-0.5 font-mono text-[11px] text-zinc-900">
                {children}
              </code>
            );
          },
          pre: ({ children }) => (
            <pre className="overflow-x-auto rounded-lg bg-zinc-900 p-2.5 font-mono text-[11px] text-zinc-100">
              {children}
            </pre>
          ),
          table: ({ children }) => (
            <div className="overflow-x-auto rounded-lg border border-zinc-200 bg-white">
              <table className="w-full border-collapse text-left text-[11px] tabular-nums">
                {children}
              </table>
            </div>
          ),
          thead: ({ children }) => <thead className="bg-zinc-100/80 text-zinc-700">{children}</thead>,
          th: ({ children }) => (
            <th className="border-b border-zinc-200 px-2 py-1 font-semibold">{children}</th>
          ),
          td: ({ children }) => (
            <td className="border-b border-zinc-100 px-2 py-1 text-zinc-700">{children}</td>
          ),
        }}
      >
        {content}
      </ReactMarkdown>
    </div>
  );
}
