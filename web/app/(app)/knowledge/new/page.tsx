"use client";

import { Suspense } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { ArticleForm } from "@/components/knowledge/article-form";
import { Card, LoadingBlock, PageHeader } from "@/components/ui";

function NewArticle() {
  const router = useRouter();
  const params = useSearchParams();
  // Prefilled when opened from a "not in the documents" knowledge gap.
  const initial = {
    title: params.get("title") ?? undefined,
    body: params.get("body") ?? undefined,
    product: params.get("product") ?? undefined,
  };
  return <ArticleForm initial={initial} onSaved={(a) => router.push(`/knowledge/${a.slug}`)} onCancel={() => router.back()} />;
}

export default function NewArticlePage() {
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader title="Yeni makale" description="Makaleler taslak olarak kaydedilir; yayınlama yönetici onayı gerektirir." />
      <Card className="p-5">
        <Suspense fallback={<LoadingBlock />}>
          <NewArticle />
        </Suspense>
      </Card>
    </div>
  );
}
