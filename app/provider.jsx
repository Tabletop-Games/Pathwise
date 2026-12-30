"use client";
import { RootProvider } from "fumadocs-ui/provider/next";
import { useStaticSearch } from "fumadocs-core/search/client";
import {
  SearchDialog,
  SearchDialogOverlay,
  SearchDialogContent,
  SearchDialogHeader,
  SearchDialogIcon,
  SearchDialogInput,
  SearchDialogClose,
  SearchDialogList,
} from "fumadocs-ui/components/dialog/search";
function Search(props) {
  const state = useStaticSearch({ from: "/Pathwise/search.json" });
  return (
    <SearchDialog {...props} {...state}>
      <SearchDialogOverlay />
      <SearchDialogContent>
        <SearchDialogHeader>
          <SearchDialogIcon />
          <SearchDialogInput />
          <SearchDialogClose />
        </SearchDialogHeader>
        <SearchDialogList />
      </SearchDialogContent>
    </SearchDialog>
  );
}
export default function Provider({ children }) {
  return (
    <RootProvider search={{ SearchDialog: Search }}>{children}</RootProvider>
  );
}
